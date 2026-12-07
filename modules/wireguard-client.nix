{ config, lib, ... }:

with lib;

let
  cfg = config.services.wireguard-client;
in {
  options.services.wireguard-client = {
    enable = mkEnableOption "Host-level WireGuard client (point-to-point overlay)";

    interface = mkOption {
      type = types.str;
      default = "wg0";
      description = "Interface name";
    };

    privateKeyFile = mkOption {
      type = types.externalPath;
      description = "Path to WireGuard private key file";
    };

    address = mkOption {
      type = types.str;
      example = "10.42.0.2/24";
      description = "IP address (with CIDR) for this client on the overlay";
    };

    listenPort = mkOption {
      type = types.nullOr types.port;
      default = null;
      description = "Optional listen port (usually unset for NAT-traversal clients)";
    };

    peerPublicKey = mkOption {
      type = types.str;
      description = "Public key of the remote peer (server)";
    };

    peerEndpoint = mkOption {
      type = types.str;
      example = "vpn.example.org:51820";
      description = "Remote peer endpoint (host:port)";
    };

    allowedIPs = mkOption {
      type = types.listOf types.str;
      default = [ "10.42.0.0/24" ];
      description = "Subnets routed through this peer. For an overlay (not exit node) keep this to the overlay CIDR only.";
    };

    persistentKeepalive = mkOption {
      type = types.int;
      default = 25;
      description = "Seconds between keepalive packets (keeps NAT mappings alive on the home router)";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = ''
        If true, add the overlay interface to
        networking.firewall.trustedInterfaces (allows ALL traffic on it).
        Default false: open only the specific ports you need via
        networking.firewall.interfaces.<iface>.allowedTCPPorts.
      '';
    };
  };

  config = mkIf cfg.enable {
    networking.wireguard.interfaces.${cfg.interface} = {
      ips = [ cfg.address ];
      privateKeyFile = cfg.privateKeyFile;
      listenPort = cfg.listenPort;
      peers = [{
        publicKey = cfg.peerPublicKey;
        endpoint = cfg.peerEndpoint;
        allowedIPs = cfg.allowedIPs;
        persistentKeepalive = cfg.persistentKeepalive;
      }];
    };

    networking.firewall.trustedInterfaces = mkIf cfg.openFirewall [ cfg.interface ];
  };
}
