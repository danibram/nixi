# Common modules - shared across all hosts
{ ... }:

{
  imports = [
    ./nix.nix
    ./ssh.nix
    ./locale.nix
    ./users.nix
    ./telegram-notify.nix
    ./fail2ban.nix
    ./podman.nix
  ];
}
