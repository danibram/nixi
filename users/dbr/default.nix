# Home-manager profile para el user `dbr`.
# Importa los módulos de dots/. Pensado para reutilizarse en darwin Y nixos.
# Si en el futuro hay un subset distinto para servidor, crear users/dbr/server.nix.
{ username, ... }:

{
  imports = [
    ../../modules/dots/git
    ../../modules/dots/starship
    ../../modules/dots/zsh
  ];

  home.username = username;
  # homeDirectory queda determinado por el sistema operativo donde se importe;
  # en darwin = /Users/<user>, en nixos = /home/<user>. Home-manager lo deduce
  # del módulo nativo, pero podemos forzarlo si hace falta:
  # home.homeDirectory = lib.mkDefault "/Users/${username}";

  home.stateVersion = "25.11";

  programs.home-manager.enable = true;
}
