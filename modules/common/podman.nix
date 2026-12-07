# Podman container support (rootful)
{ config, lib, pkgs, ... }:

with lib;

{
  options.services.podman = {
    enable = mkEnableOption "Podman container support";
    dockerCompat = mkOption {
      type = types.bool;
      default = true;
      description = "Enable Docker CLI compatibility";
    };
  };

  config = mkIf config.services.podman.enable {
    virtualisation.podman = {
      enable = true;
      dockerCompat = config.services.podman.dockerCompat;
      dockerSocket.enable = true;  # Enable Docker-compatible API socket for cAdvisor
      autoPrune.enable = true;
      extraPackages = [ pkgs.zfs ];
      defaultNetwork.settings = {
        dns_enabled = true;
      };
    };

    virtualisation.oci-containers = {
      backend = "podman";
    };

    # Firewall rules for podman0 interface (DNS)
    networking.firewall.interfaces.podman0.allowedUDPPorts =
      lib.optionals config.virtualisation.podman.enable [ 53 ];
  };
}
