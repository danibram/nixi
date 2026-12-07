# Users configuration
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.common.users;
in {
  options.common.users = {
    enable = mkEnableOption "Common user setup";

    enableFish = mkOption {
      type = types.bool;
      default = true;
      description = "Enable the fish shell system-wide.";
    };

    disableRootSSHKeys = mkOption {
      type = types.bool;
      default = true;
      description = "Ensure root has no SSH authorized keys configured.";
    };

    main = {
      name = mkOption {
        type = types.str;
        default = "luke";
        description = "Primary interactive user name.";
      };

      description = mkOption {
        type = types.str;
        default = "Luke";
        description = "GECOS/description for the primary user.";
      };

      uid = mkOption {
        type = types.nullOr types.int;
        default = null;
        description = "UID for the primary user (null = let NixOS choose).";
      };

      primaryGroup = mkOption {
        type = types.str;
        default = "users";
        description = "Primary group for the user.";
      };

      extraGroups = mkOption {
        type = types.listOf types.str;
        default = [ "wheel" ];
        description = "Additional groups for the user.";
      };

      authorizedKeys = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "SSH authorized keys for the primary user.";
      };

      shell = mkOption {
        type = types.package;
        default = pkgs.fish;
        description = "Login shell package for the primary user.";
      };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      users.users.${cfg.main.name} = {
        isNormalUser = true;
        description = cfg.main.description;
        group = cfg.main.primaryGroup;
        extraGroups = cfg.main.extraGroups;
        openssh.authorizedKeys.keys = cfg.main.authorizedKeys;
        shell = cfg.main.shell;
      } // optionalAttrs (cfg.main.uid != null) { uid = cfg.main.uid; };
    }
    (mkIf cfg.disableRootSSHKeys {
      users.users.root.openssh.authorizedKeys.keys = [ ];
    })
    (mkIf cfg.enableFish {
      programs.fish.enable = true;
    })
  ]);
}