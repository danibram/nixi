{ config, lib, network, ... }:

let
  cloudflare = lib.partition (range: lib.hasInfix ":" range) config.services.caddy-proxy.trustedProxies;
  publicWeb = "-i ${network.hoth.publicInterface} -p tcp -m multiport --dports 80,443";
  sources = ranges: lib.escapeShellArg (lib.concatStringsSep "," ranges);
in
{
  assertions = [
    {
      assertion = cloudflare.right != [ ] && cloudflare.wrong != [ ];
      message = "Hoth's public web firewall requires Cloudflare IPv4 and IPv6 ranges.";
    }
  ];

  networking.firewall.extraCommands = ''
    ip46tables -I nixos-fw ${publicWeb} -j nixos-fw-refuse
    iptables -w -I nixos-fw ${publicWeb} -s ${sources cloudflare.wrong} -j nixos-fw-accept
    ip6tables -w -I nixos-fw ${publicWeb} -s ${sources cloudflare.right} -j nixos-fw-accept
  '';
}
