# Firewall configuration
{ ... }:

{
  networking.firewall = {
    enable = true;

    # Allowed TCP ports
    allowedTCPPorts = [
      22    # SSH
      139   # Samba (NetBIOS Session)
      445   # Samba (SMB)
     9091  # Transmission web UI
     51413 # Transmission peer port
     2283  # Immich
     3923  # Copyparty
     3000  # Grafana
     9090  # Prometheus
     8080  # Homepage
    ];

    # Allowed UDP ports
    allowedUDPPorts = [
      137   # Samba (NetBIOS Name Service)
      138   # Samba (NetBIOS Datagram)
      5353  # Avahi/mDNS (network discovery)
      51413 # Transmission peer port (UDP)
    ];

    # Log denied connections (useful for debugging)
    logRefusedConnections = true;
  };
}
