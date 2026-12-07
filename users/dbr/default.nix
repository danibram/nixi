# Home-manager profile for the user `dbr`.
# Imports the modules in dots/ and works on both darwin and NixOS.
# If a server needs a different subset, create users/dbr/server.nix.
{ username, ... }:

{
  imports = [
    ../../modules/dots/git
    ../../modules/dots/starship
    ../../modules/dots/zsh
  ];

  home.username = username;
  # homeDirectory depends on the OS that imports this profile: /Users/<user>
  # on darwin, /home/<user> on NixOS. Home-manager reads it from the system
  # module; set it here only if that is ever wrong:
  # home.homeDirectory = lib.mkDefault "/Users/${username}";

  home.stateVersion = "25.11";

  programs.home-manager.enable = true;
}
