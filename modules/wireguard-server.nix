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

    interface = mkOption {
      type = types.str;
      default = "wg0";
      description = "Name of the WireGuard interface.";
    };

    externalInterface = mkOption {
      type = types.str;
      example = "enp1s0";
      description = "Public interface that peer traffic is masqueraded through.";
    };

    nat = mkOption {
      type = types.bool;
      default = true;
      description = "Masquerade IPv4 traffic from peers out of externalInterface. Disable for an overlay-only network.";
    };
  };

  config = mkIf cfg.enable {
    # IPv4 forwarding for NAT. IPv6 forwarding stays off: NAT is IPv4 only and
    # forwarding makes the kernel ignore router advertisements.
    boot.kernel.sysctl."net.ipv4.ip_forward" = mkIf cfg.nat (mkDefault true);

    # Open WireGuard port in firewall
    networking.firewall.allowedUDPPorts = [ cfg.port ];

    # WireGuard interface
    networking.wireguard.interfaces.${cfg.interface} = {
      listenPort = cfg.port;
      privateKeyFile = cfg.privateKeyFile;
      ips = [ cfg.address ];

      peers = map (peer: {
        publicKey = peer.publicKey;
        allowedIPs = peer.allowedIPs;
      }) cfg.peers;
    };

    # Enable NAT/masquerade for traffic from WireGuard tunnel
    networking.nat = mkIf cfg.nat {
      enable = true;
      enableIPv6 = false;
      internalInterfaces = [ cfg.interface ];
      externalInterface = cfg.externalInterface;
    };
  };
}
