{ lib, ... }:

{
  common.users = {
    enable = true;

    # Keep current values, but make them explicit/overridable.
    main = {
      name = "luke";
      description = "Luke";
      uid = 1000;
      primaryGroup = "users";
      extraGroups = [ "wheel" ];
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDnXSnUYzBAcEBLlbRwaiwHATTfdQEAqJJURN755MjxG luke@scarif"
      ];
    };

    enableFish = true;
    disableRootSSHKeys = true;
  };

  users.users.scarif-deploy = {
    isNormalUser = true;
    description = "Scarif deployment";
    openssh.authorizedKeys.keys = [ (lib.fileContents ./deploy_key.pub) ];
  };

  nix.settings.trusted-users = [ "scarif-deploy" ];

  security.sudo.extraRules = [
    {
      users = [ "scarif-deploy" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
}
