{ config, pkgs, ... }:

{
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "check-disks";

      runtimeInputs = [ pkgs.smartmontools pkgs.gawk pkgs.gnused pkgs.coreutils pkgs.util-linux pkgs.hdparm ];

      text = ''
        export HOST_NAME="${config.networking.hostName}"
      '' + (builtins.readFile ./check-disks.sh);
    })
  ];
}
