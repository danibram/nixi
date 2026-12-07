{ config, pkgs, inputs, ... }:

let
  deployKey = pkgs.lib.fileContents ./deploy_key.pub;
in
{
  age.secrets.hoth_console_password.file = "${inputs.secrets}/hoth_console_password.age";

  users.mutableUsers = false;
  users.users.luke.hashedPasswordFile = config.age.secrets.hoth_console_password.path;

  common.users = {
    enable = true;

    main = {
      name = "luke";
      description = "Luke";
      uid = 1000;
      primaryGroup = "users";
      extraGroups = [ "wheel" ];
      authorizedKeys = [
        deployKey
      ];
      shell = pkgs.zsh;
    };

    enableFish = false;
    disableRootSSHKeys = true;
  };
}
