# scarif's firewall: LAN clients and Tailscale devices reach SSH, the local
# HTTPS sites, Samba and Immich. hoth reaches only what wg0 opens.
{ network, ... }:

let
  trusted = {
    allowedTCPPorts = [
      69    # SSH
      139   # Samba (NetBIOS session)
      445   # Samba (SMB)
      2283  # Immich, for apps that use the address directly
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
