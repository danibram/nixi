{ config, lib, pkgs, ... }:

let
  interface = config.services.tailscale.interfaceName;
  allowed = config.networking.firewall.interfaces.${interface};
  allow = protocol: ports: lib.optionalString (ports != [ ]) ''
    ${protocol} dport { ${lib.concatMapStringsSep ", " toString (lib.unique ports)} } accept
  '';
  nft = "${pkgs.nftables}/bin/nft";
  rules = pkgs.writeText "tailnet-ingress.nft" ''
    destroy table inet nixi_tailnet
    table inet nixi_tailnet {
      chain input {
        type filter hook input priority -10; policy accept;
        iifname != "${interface}" return
        ct state established,related accept
        meta l4proto { icmp, ipv6-icmp } accept
        ${allow "tcp" allowed.allowedTCPPorts}
        ${allow "udp" allowed.allowedUDPPorts}
        counter drop
      }
    }
  '';
in {
  config = lib.mkIf config.services.tailscale.enable {
    # Filter local traffic before ts-input accepts it. Leave subnet routing alone.
    systemd.services.tailnet-ingress = {
      description = "Filter traffic to local services from Tailscale";
      wantedBy = [ "multi-user.target" ];
      before = [ "tailscaled.service" ];
      reloadIfChanged = true;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${nft} -f ${rules}";
        ExecReload = "${nft} -f ${rules}";
        ExecStop = "${nft} destroy table inet nixi_tailnet";
      };
    };
    systemd.services.tailscaled.requires = [ "tailnet-ingress.service" ];
  };
}
