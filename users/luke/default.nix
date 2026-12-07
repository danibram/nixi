# Home-manager profile for the unix user `luke` on hoth.
# Same person as `dbr` on the Mac, with another username and without the
# Mac-only pieces (modules/dots/git refers to Sourcetree and `code --wait`).
{ username, lib, pkgs, ... }:

{
  imports = [
    ../../modules/dots/starship
    ../../modules/dots/zsh
  ];

  home.username = username;
  home.homeDirectory = lib.mkDefault "/home/${username}";
  home.stateVersion = "25.11";

  home.sessionVariables = {
    EDITOR = "vim";
    LANG = "es_ES.UTF-8";
  };

  programs.git = {
    enable = true;
    settings = {
      user.name = "Daniel Biedma";
      user.email = "3658914+danibram@users.noreply.github.com";
      init.defaultBranch = "main";
      core.editor = "vim";
      color.ui = true;
    };
  };

  programs.home-manager.enable = true;
}
