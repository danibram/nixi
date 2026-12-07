{ config, lib, pkgs, ... }:

{
  options.programs.check-disks.enable = lib.mkEnableOption "the check-disks command, a disk health and power state summary";

  config = lib.mkIf config.programs.check-disks.enable {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "check-disks";

        runtimeInputs = [ pkgs.smartmontools pkgs.gawk pkgs.gnused pkgs.coreutils pkgs.util-linux pkgs.hdparm ];

        text = ''
          export HOST_NAME="${config.networking.hostName}"
        '' + (builtins.readFile ./check-disks.sh);
      })
    ];
  };
}
