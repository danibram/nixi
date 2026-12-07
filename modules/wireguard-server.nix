# WireGuard Server module for VPN exit node
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.wireguard-server;
in {
  options.services.wireguard-server = {
    enable = mkEnableOption "WireGuard VPN server";

    port = mkOption {
      type = types.port;
      default = 51820;
      description = "UDP port for WireGuard server";
    };

    privateKeyFile = mkOption {
      type = types.externalPath;
      description = "Path to WireGuard server private key file";
    };

    peers = mkOption {
      type = types.listOf (types.submodule {
        options = {
          publicKey = mkOption {
            type = types.str;
            description = "Public key of the peer";
          };
          allowedIPs = mkOption {
            type = types.listOf types.str;
            description = "Allowed IPs for this peer";
          };
        };
      });
      default = [ ];
      description = "List of WireGuard peers";
    };

    address = mkOption {
      type = types.str;
      default = "10.42.0.1/24";
      description = "WireGuard server IP address";
    };

    externalInterface = mkOption {
      type = types.str;
      default = "eth0";
      description = "External network interface for NAT (usually eth0 or ens3 on Hetzner)";
    };
  };

  config = mkIf cfg.enable {
    # Enable IP forwarding for NAT
    boot.kernel.sysctl."net.ipv4.ip_forward" = mkDefault true;
    boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = mkDefault true;

    # Open WireGuard port in firewall
    networking.firewall.allowedUDPPorts = [ cfg.port ];

    # WireGuard interface
    networking.wireguard.interfaces.wg0 = {
      listenPort = cfg.port;
      privateKeyFile = cfg.privateKeyFile;
      ips = [ cfg.address ];

      peers = map (peer: {
        publicKey = peer.publicKey;
        allowedIPs = peer.allowedIPs;
      }) cfg.peers;
    };

    # Enable NAT/masquerade for traffic from WireGuard tunnel
    networking.nat = {
      enable = true;
      enableIPv6 = false;
      internalInterfaces = [ "wg0" ];
      externalInterface = cfg.externalInterface;
    };
  };
}
