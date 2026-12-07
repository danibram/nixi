{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.tasmota-exporter;

  pythonEnv = pkgs.python3.withPackages (ps: with ps; [
    requests
    prometheus-client
  ]);

in {
  options.services.tasmota-exporter = {
    enable = mkEnableOption "Tasmota Prometheus exporter";

    tasmotaIp = mkOption {
      type = types.str;
      example = "192.0.2.10";
    };

    username = mkOption {
      type = types.str;
      default = "admin";
    };

    passwordFilePath = mkOption {
      type = types.path;
      description = "Path to age decrypted password file";
    };

    port = mkOption {
      type = types.port;
      default = 8000;
    };

    deviceName = mkOption {
      type = types.str;
      default = "tasmota";
    };
  };

  config = mkIf cfg.enable {

    users.users.tasmota-exporter = {
      isSystemUser = true;
      group = "tasmota-exporter";
    };

    users.groups.tasmota-exporter = {};

    systemd.services.tasmota-exporter = {
      description = "Tasmota Prometheus Exporter";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        ExecStart = ''
          ${pythonEnv}/bin/python \
            ${./tasmota_exporter.py}
        '';

        Restart = "always";
        User = "tasmota-exporter";
        Group = "tasmota-exporter";

        Environment = [
          "TASMOTA_IP=${cfg.tasmotaIp}"
          "TASMOTA_USER=${cfg.username}"
          "EXPORTER_PORT=${toString cfg.port}"
          "DEVICE_NAME=${cfg.deviceName}"
        ];

        EnvironmentFile = cfg.passwordFilePath;
      };
    };

    networking.firewall.allowedTCPPorts = [ cfg.port ];
  };
}
