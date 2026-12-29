{ config, lib, pkgsUnstable, ... }:

with lib;

let
  cfg = config.services.podman-services.immich;
  immichMediaLocation = "/var/lib/immich";
in {
  options.services.podman-services.immich = {
    enable = mkEnableOption "Immich photo management";
    port = mkOption {
      type = types.int;
      default = 2283;
      description = "Port for Immich service";
    };
    mediaLocation = mkOption {
      type = types.str;
      default = "/mnt/docker/immich";
      description = "Host path where Immich stores all media (recommended on SSD)";
    };
    group = mkOption {
      type = types.str;
      default = "users";
      description = "Group for Immich service";
    };
  };

  config = mkIf cfg.enable {
    # Add immich user to video/render groups for hardware acceleration
    users.users.immich.extraGroups = [ "video" "render" ];

    # Create the actual media directory on the host
    systemd.tmpfiles.rules = [
      "d ${cfg.mediaLocation} 0775 immich ${cfg.group} - -"
    ];

    # Bind mount: map custom media location to where Immich expects it
    fileSystems."${immichMediaLocation}" = {
      device = cfg.mediaLocation;
      fsType = "none";
      options = [ "bind" ];
    };

    systemd.services.immich-machine-learning = {
      environment.XDG_RUNTIME_DIR = "/run/immich-machine-learning";
      serviceConfig = {
        RuntimeDirectory = "immich-machine-learning";
        RuntimeDirectoryMode = "0700";
      };
    };

    services.immich = {
      enable = true;
      # The separate nixpkgs input pins Immich independently of the system.
      # cfg.package.machine-learning also feeds the ML service, so this
      # upgrades both server and machine-learning together.
      package = pkgsUnstable.immich;
      host = "0.0.0.0";
      port = cfg.port;
      mediaLocation = immichMediaLocation;
      group = cfg.group;
      environment = {
        IMMICH_LOG_LEVEL = "log";
      };
    };
  };
}
