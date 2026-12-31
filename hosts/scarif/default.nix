# Host: scarif
# This file should stay minimal - logic lives in modules
{ config, network, pkgs, lib, inputs, ... }:

{
  imports = [
    ../../modules/services/konae/monitor.nix
    ./hardware.nix
    ./binaries.nix
    ./raid.nix
    ../../modules/journal-retention.nix
    ./podman.nix
    ./nas.nix
    ./monitoring.nix
    ./local-web.nix
    ./konae.nix
    ./users.nix
    ../../modules/common
    ../../modules/services
  ];

  networking = {
    hostId = "77674080";
    hostName = "scarif";
    interfaces = {
      enp7s0 = {
        useDHCP = false;
        ipv4.addresses = [ {
          address = "10.0.0.2";
          prefixLength = 24;
        } ];
        # PowerTOP shows WoL enabled by default; disable to allow deeper NIC sleep.
        # Flip to `true` if you rely on Wake-on-LAN.
        wakeOnLan.enable = lib.mkDefault false;
      };
    };
    defaultGateway = "10.0.0.1";
    nameservers = [ "1.1.1.1" "1.0.0.1" ];
  };

  # Extra (unused) ports: do NOT manage them as "interfaces" (can keep them UP).
  # Instead: force WoL off and set link DOWN to reduce PHY/PCIe activity.
  systemd.services.nic-unused-down = {
    description = "Disable unused NICs (WoL off + link down)";
    wantedBy = [ "multi-user.target" ];
    # Run late so nothing else re-enables them after we disable.
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = let
        script = pkgs.writeShellScript "nic-unused-down" ''
          set -euo pipefail
          for iface in enp4s0 enp5s0 enp6s0; do
            if [ -e "/sys/class/net/$iface" ]; then
              ${pkgs.ethtool}/bin/ethtool -s "$iface" wol d || true
              ${pkgs.iproute2}/bin/ip link set dev "$iface" down || true
            fi
          done
        '';
      in "${script}";
      RemainAfterExit = true;
    };
  };

  # BOOTLOADER (required)
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Safety: ensure GRUB is not accidentally enabled elsewhere
  boot.loader.grub.enable = false;

  services.openssh.settings.KbdInteractiveAuthentication = false;

  services.tailscale = {
    enable = true;
    openFirewall = true;
    useRoutingFeatures = "server";
    extraSetFlags = [ "--advertise-routes=10.0.0.0/24" ];
    authKeyFile = config.age.secrets.tailscale_auth_key.path;
  };

  # Tailscale auth key secret
  age.secrets.tailscale_auth_key = {
    file = "${inputs.secrets}/tailscale_auth_key.age";
    mode = "0400";  # Read-only for root
  };

  # OpenFan Controller — temperature-driven fan control for the 4 WD Ultrastar
  # 16TB HDDs in the `tank` pool (sda-sdd) + case airflow tied to CPU/MB/NVMe.
  # Firmware exposes ttyACM0 (control, iface 00) + ttyACM1 (passthrough); we
  # pin the symlink to interface 00.
  services.openfan = {
    enable = true;
    usb = {
      idVendor  = "2e8a";  # Raspberry Pi (RP2040 inside the OpenFan)
      idProduct = "000a";
      interface = "00";
    };
    hdds = [
      "/dev/disk/by-id/ata-WDC_WUH721816ALN6L6_2PH8LN4J"   # tank
      "/dev/disk/by-id/ata-WDC_WUH721816ALN6L6_2PH8GWEJ"
      "/dev/disk/by-id/ata-WDC_WUH721816ALN6L6_2PH7EK6J"
      "/dev/disk/by-id/ata-WDC_WUH721816ALN6L6_2PH6WXRJ"
    ];
    fanGroups = {
      disks = { channels = [ 0 ]; sources = [ "hdd" ]; };
      case  = { channels = [ 1 ]; sources = [ "cpu" "mb" "nvme" ]; };
    };
    caddy.enable = true;  # fans.local.dbr.io behind services.caddy-proxy
    caddy.virtualHost = "fans.local.dbr.io";
  };

  programs.check-disks.enable = true;

  services.tasmota-exporter = {
    enable = true;
    tasmotaIp = "10.0.0.10";
    username = "admin";
    passwordFilePath = config.age.secrets.tasmota-pass.path;
    deviceName = "refoss_p11";
    port = 8888;
  };


  age.secrets.tasmota-pass = {
    file = "${inputs.secrets}/tasmota-pass.age";
    mode = "0400";
  };

  # WireGuard overlay to hoth (10.200.200.0/24).
  # Used so immich-public-proxy on hoth can reach Immich here at :2283.
  # Terraform writes the peer address to terraform/hoth-network.json.
  # Check it with terraform -chdir=terraform output -raw server_ipv4.
  services.wireguard-client = {
    enable = true;
    privateKeyFile = config.age.secrets.wireguard_scarif_private_key.path;
    address = "${network.wireguard.scarif}/${toString network.wireguard.prefixLength}";
    peerPublicKey = "Xbd5KHHKB7S1GELhCiAp+wYi1aoVKYSnbAg9183oShw=";
    peerEndpoint = "${network.hothPublicIPv4}:${toString network.wireguard.listenPort}";
    allowedIPs = [ network.wireguard.subnet ];
    persistentKeepalive = 25;
  };

  age.secrets.wireguard_scarif_private_key = {
    file = "${inputs.secrets}/wireguard_scarif_private_key.age";
    mode = "0400";
  };

  # Allow hoth's immich-public-proxy to hit Immich (2283) over the wg0 overlay.
  networking.firewall.interfaces.wg0.allowedTCPPorts = [ config.services.immich.port ];

  services.nfs-server = {
    enable = true;
    firewallInterfaces = [ network.scarif.lanInterface ];
    exportPath = "/mnt/media";
    allowedNetwork = "10.0.0.103/32";
    async = true;  # Faster writes; a crash can lose the last seconds of writes

    # Security: map all clients to luke:users
    allSquash = true;
    anonUid = 1000;  # luke
    anonGid = 100;   # users
  };

  # NixOS release version (set to the version you initially installed)
  system.stateVersion = "25.11";
}
