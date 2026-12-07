# OpenFan Controller + temperature-driven fan control loop.
#
# Two pieces wired together by this module:
#   1. The vendor's OpenFan web UI as a Podman container (USB device passed in).
#   2. A host-level systemd timer + Python script that polls HDD and hwmon
#      temperatures, computes per-fan-group PWM via linear-interpolated
#      curves with asymmetric hysteresis, and pushes values to the OpenFan
#      HTTP API. Sleeping HDDs are detected via `hdparm -C` (no wake-up).
#
# Activate per host with e.g.:
#
#   services.openfan = {
#     enable = true;
#     usb = { idVendor = "1209"; idProduct = "614f"; };  # lsusb on the box
#     hdds = [ "/dev/disk/by-id/ata-..." ... ];          # prefer by-id
#     fanGroups = {
#       disks = { channels = [ 1 2 ]; sources = [ "hdd" ]; };
#       case  = { channels = [ 3 4 ]; sources = [ "cpu" "mb" "nvme" ]; };
#     };
#   };
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.openfan;

  pythonEnv = pkgs.python3.withPackages (ps: with ps; [ requests ]);

  # Serialized config consumed by control.py at runtime.
  runtimeConfig = pkgs.writeText "openfan-control.json" (builtins.toJSON {
    inherit (cfg) apiUrl floorPwm cacheTtlSec hysteresisUp hysteresisDown
                  watchdogSec hdds fanGroups curves hwmonSources;
    metrics = cfg.metrics.enable;
    textfileDir = cfg.metrics.textfileDir;
    stateDir = "/var/lib/openfan-control";
  });

  fanGroupType = types.submodule {
    options = {
      channels = mkOption {
        type = types.listOf types.ints.unsigned;
        description = "OpenFan channel numbers (0-indexed, 0-9) that belong to this group.";
      };
      sources = mkOption {
        type = types.listOf (types.enum [ "hdd" "cpu" "mb" "nvme" ]);
        description = "Temperature sources fed into this group's curve (max across all, floored).";
      };
    };
  };
in {
  # services.caddy-proxy is set below, so its options must exist.
  imports = [ ../caddy.nix ];

  options.services.openfan = {
    enable = mkEnableOption "OpenFan controller container and thermal control loop";

    apiUrl   = mkOption { type = types.str;  default = "http://127.0.0.1:3001"; };
    hostPort = mkOption { type = types.port; default = 3001;
      description = "Host port the OpenFan container binds on 127.0.0.1 (avoid 3000 if Grafana is on the same host)."; };
    image    = mkOption { type = types.str;  default = "ghcr.io/sasakaranovic/openfancontroller@sha256:6ef9d203147a40a3b4a53a712a3245e32922534f3f09d9521da4c9f07a71e273";
      description = "OpenFan web UI image, pinned by digest."; };

    usb = {
      idVendor  = mkOption { type = types.str; example = "1209";
        description = "OpenFan USB idVendor (hex, no 0x). Find with `lsusb`."; };
      idProduct = mkOption { type = types.str; example = "614f";
        description = "OpenFan USB idProduct (hex, no 0x)."; };
      symlink   = mkOption { type = types.str; default = "openfan";
        description = "Stable /dev symlink for the OpenFan serial device."; };
      interface = mkOption { type = types.str; default = "00";
        description = ''
          USB interface number (2-digit hex string) to bind the symlink to.
          OpenFan firmware exposes two CDC ACM endpoints; interface 00 is the
          control endpoint used by the web app. Pinning prevents both
          ttyACMx nodes from racing for /dev/<symlink>.
        '';
      };
    };

    interval       = mkOption { type = types.str;            default = "30s"; };
    floorPwm       = mkOption { type = types.ints.between 0 100; default = 25;
      description = "Minimum PWM applied to every group regardless of temperature."; };
    cacheTtlSec    = mkOption { type = types.ints.positive;  default = 600;
      description = "Seconds the last reading of a sleeping HDD remains valid."; };
    hysteresisUp   = mkOption { type = types.ints.between 0 100; default = 1;
      description = "PWM points required to RAISE the target (react fast to heat)."; };
    hysteresisDown = mkOption { type = types.ints.between 0 100; default = 5;
      description = "PWM points required to LOWER the target (avoid oscillation)."; };
    watchdogSec    = mkOption { type = types.ints.positive;  default = 300;
      description = "If no successful API push has happened in this many seconds, force all groups to 100%% next tick."; };

    hdds = mkOption {
      type = types.listOf types.str;
      default = [];
      example = [ "/dev/disk/by-id/ata-WDC_WD80EFZZ-68BTXN0_XXXX" ];
      description = "HDD devices fed into the `hdd` source. Prefer /dev/disk/by-id/*.";
    };

    fanGroups = mkOption {
      type = types.attrsOf fanGroupType;
      default = {};
      example = literalExpression ''
        {
          disks = { channels = [ 1 2 ]; sources = [ "hdd" ]; };
          case  = { channels = [ 3 4 ]; sources = [ "cpu" "mb" "nvme" ]; };
        }
      '';
      description = "Logical groups of OpenFan channels driven by a shared set of curves.";
    };

    curves = mkOption {
      type = types.attrsOf (types.listOf (types.listOf types.number));
      default = {
        hdd  = [ [ 35 25 ] [ 42 55 ] [ 48 90 ] [ 52 100 ] ];
        cpu  = [ [ 55 25 ] [ 70 60 ] [ 85 100 ] ];
        mb   = [ [ 45 25 ] [ 60 80 ] [ 70 100 ] ];
        nvme = [ [ 50 25 ] [ 70 90 ] ];
      };
      description = "Per-source piecewise linear curves: list of [tempC pwmPct] breakpoints, ascending tempC.";
    };

    hwmonSources = mkOption {
      type = types.attrsOf (types.listOf types.str);
      default = {
        cpu  = [ "coretemp" "k10temp" "zenpower" ];
        mb   = [ "it87" "it8628" "nct6775" "nct6779" "nct6798" ];
        nvme = [ "nvme" ];
      };
      description = "Source → candidate hwmon `name` values. First match wins per source; override if auto-detect picks wrong.";
    };

    metrics = {
      enable      = mkOption { type = types.bool; default = true;
        description = "Write Prometheus textfile metrics for temps, target/actual PWM and RPM."; };
      textfileDir = mkOption { type = types.path; default = "/var/lib/prometheus-node-exporter";
        description = "Node exporter textfile collector directory."; };
    };

    caddy = {
      enable      = mkOption { type = types.bool; default = false;
        description = "Wire the OpenFan web UI behind services.caddy-proxy."; };
      virtualHost = mkOption { type = types.str; example = "fans.example.org"; };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      { assertion = cfg.fanGroups != {};
        message = "services.openfan.fanGroups must contain at least one group."; }
      { assertion = cfg.hysteresisDown >= cfg.hysteresisUp;
        message = "services.openfan: hysteresisDown should be >= hysteresisUp (slow-down, fast-up)."; }
    ];

    # Match against ENV{} set by udev's usb_id builtin on the tty device
    # itself. ATTRS{} matching can't work here because idVendor/idProduct
    # live on the USB-device parent (1-6) while bInterfaceNumber lives on
    # the CDC interface parent (1-6:1.0), and udev requires ALL ATTRS in a
    # single rule to match the SAME parent.
    services.udev.extraRules = ''
      SUBSYSTEM=="tty", ENV{ID_USB_VENDOR_ID}=="${cfg.usb.idVendor}", ENV{ID_USB_MODEL_ID}=="${cfg.usb.idProduct}", ENV{ID_USB_INTERFACE_NUM}=="${cfg.usb.interface}", SYMLINK+="${cfg.usb.symlink}", MODE="0660", GROUP="dialout"
    '';

    virtualisation.oci-containers.containers.openfan = {
      image = cfg.image;
      autoStart = true;
      ports = [ "127.0.0.1:${toString cfg.hostPort}:3000" ];
      extraOptions = [ "--device=/dev/${cfg.usb.symlink}" ];
    };

    systemd.tmpfiles.rules = [
      "d /var/lib/openfan-control 0750 root root -"
    ] ++ optional cfg.metrics.enable
      "d ${cfg.metrics.textfileDir} 0755 root root -";

    systemd.services.openfan-control = {
      description = "OpenFan temperature-driven control loop";
      after = [ "podman-openfan.service" "network.target" ];
      wants = [ "podman-openfan.service" ];
      path = with pkgs; [ smartmontools hdparm ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pythonEnv}/bin/python ${./control.py}";
        Environment = [ "OPENFAN_CONFIG=${runtimeConfig}" ];
        # Root for smartctl and hdparm on raw block devices. The only network
        # peer is the OpenFan container on loopback.
        User = "root";
        StateDirectory = "openfan-control";
        StateDirectoryMode = "0750";
        TimeoutStartSec = "60s";
        CapabilityBoundingSet = [ "CAP_SYS_RAWIO" "CAP_SYS_ADMIN" "CAP_DAC_READ_SEARCH" ];
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ReadWritePaths = optional cfg.metrics.enable cfg.metrics.textfileDir;
        ProtectHome = true;
        PrivateTmp = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
      };
    };

    systemd.timers.openfan-control = {
      description = "Tick the OpenFan control loop";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = cfg.interval;
        AccuracySec = "5s";
      };
    };

    services.caddy-proxy = mkIf cfg.caddy.enable {
      virtualHosts.${cfg.caddy.virtualHost} = {
        proxyPass = "http://127.0.0.1:${toString cfg.hostPort}";
      };
    };
  };
}
