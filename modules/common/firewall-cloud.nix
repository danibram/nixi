{ ... }:

{
  networking.firewall = {
    enable = true;

    # Keep this minimal for cloud hosts; services open ports as needed.

    logRefusedConnections = true;
  };
}
