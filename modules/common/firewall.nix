# scarif's firewall: LAN clients and Tailscale devices reach SSH, the local
# HTTPS sites and Samba. Immich is only reachable through Caddy
# (photos.local.dbr.io) and, for hoth, through wg0.
#
# tailnet-ingress applies the tailscale0 port list before ts-input accepts
# local traffic. The NixOS firewall alone runs too late for that interface.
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
