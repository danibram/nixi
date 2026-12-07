# WireGuard client in network namespace
# Based on nix-config-nottabee implementation
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.wireguard-netns;
in {
  options.services.wireguard-netns = {
    enable = mkEnableOption "WireGuard client network namespace";

    namespace = mkOption {
      type = types.str;
      default = "wg_client";
      description = "Network namespace name";
    };

    configFile = mkOption {
      type = types.path;
      description = "Path to WireGuard config file (not wg-quick format)";
      example = lib.literalExpression ''
        pkgs.writeText "wg0.conf" '''
          [Interface]
          PrivateKey = <client's privatekey>

          [Peer]
          PublicKey = <server's publickey>
          Endpoint = <server's ip>:51820
          AllowedIPs = 0.0.0.0/0
        '''
      '';
    };

    privateIP = mkOption {
      type = types.str;
      description = "Private IP address for the WireGuard interface (e.g., 10.200.200.2/24)";
    };

    dnsIP = mkOption {
      type = types.str;
      default = "9.9.9.9";
      description = "DNS server IP for the namespace";
    };
  };

  config = mkIf cfg.enable {
    # Template service for creating network namespaces
    systemd.services."netns@" = {
      description = "%I network namespace";
      before = [ "network.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.iproute2}/bin/ip netns add %I";
        ExecStop = "${pkgs.iproute2}/bin/ip netns del %I";
      };
    };

    # DNS resolver for the namespace
    environment.etc."netns/${cfg.namespace}/resolv.conf".text = "nameserver ${cfg.dnsIP}";

    # WireGuard interface service in namespace
    systemd.services.${cfg.namespace} = {
      description = "${cfg.namespace} WireGuard interface";
      bindsTo = [ "netns@${cfg.namespace}.service" ];
      requires = [ "network-online.target" ];
      after = [ "netns@${cfg.namespace}.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart =
          with pkgs;
          writers.writeBash "wg-up" ''
            set -e
            ${iproute2}/bin/ip link add wg0 type wireguard
            ${iproute2}/bin/ip link set wg0 netns ${cfg.namespace}
            ${iproute2}/bin/ip -n ${cfg.namespace} address add ${cfg.privateIP} dev wg0
            ${iproute2}/bin/ip netns exec ${cfg.namespace} \
            ${wireguard-tools}/bin/wg setconf wg0 ${cfg.configFile}
            ${iproute2}/bin/ip -n ${cfg.namespace} link set wg0 up
            ${iproute2}/bin/ip -n ${cfg.namespace} link set lo up
            ${iproute2}/bin/ip -n ${cfg.namespace} route add default dev wg0
          '';
        ExecStop =
          with pkgs;
          writers.writeBash "wg-down" ''
            set -e
            ${iproute2}/bin/ip -n ${cfg.namespace} route del default dev wg0 || true
            ${iproute2}/bin/ip -n ${cfg.namespace} link del wg0 || true
          '';
      };
    };
  };
}
