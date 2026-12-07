# Home-manager profile para el unix-user `luke` (servidor hoth).
# Misma persona que `dbr` en el Mac pero username distinto + sin las piezas
# Mac-only (modules/dots/git tiene refs a Sourcetree / `code --wait`).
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
