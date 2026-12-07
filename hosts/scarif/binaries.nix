
{ config, lib, pkgs, inputs, pkgsUnstable, ... }:
{
  environment.systemPackages = with pkgs; [
    lm_sensors
    glances
    hdparm
    hddtemp
    smartmontools
    go
    gopls
    gotools
    cpufrequtils
    gnumake
    gcc
    zfs
    pkgsUnstable.immich-go
    htop
  ];
}