# scarif's firewall: LAN clients and Tailscale devices reach SSH, the local
# HTTPS sites and Samba. Immich is only reachable through Caddy
# (photos.local.dbr.io) and, for hoth, through wg0.
#
# tailscaled puts `-i tailscale0 -j ACCEPT` in its ts-input chain before
# nixos-fw, so the tailscale0 rules below do not restrict anything: every port
# that listens beyond loopback is reachable from the tailnet. Only Tailscale's
# access rules limit that.
{ network, ... }:

let
  trusted = {
    allowedTCPPorts = [
      69    # SSH
      139   # Samba (NetBIOS session)
      445   # Samba (SMB)
    ];
    allowedUDPPorts = [
      137   # Samba (NetBIOS name service)
      138   # Samba (NetBIOS datagram)
    ];
  };
in
{
  services.openssh.openFirewall = false;

  networking.firewall = {
    enable = true;
    interfaces.${network.scarif.lanInterface} = trusted // {
      allowedUDPPorts = trusted.allowedUDPPorts ++ [ 5353 ];  # mDNS
    };
    interfaces.tailscale0 = trusted;
    logRefusedConnections = true;
  };
}
