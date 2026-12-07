{ config, lib, ... }:

let
  cfg = config.services.podman-services.whoami;
in
{
  options.services.podman-services.whoami = {
    enable = lib.mkEnableOption "whoami (demo HTTP service)";

    port = lib.mkOption {
      type = lib.types.int;
      default = 8081;
      description = "Host port to expose whoami on";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers.whoami = {
      image = "traefik/whoami:latest";
      autoStart = true;
      ports = [
        "${toString cfg.port}:80"
      ];
    };

    networking.firewall.allowedTCPPorts = [ cfg.port ];
  };
}
