# Fail2ban configuration for protecting services from brute force attacks
{ config, lib, pkgs, ... }:

{
  # Enable fail2ban with SSH protection
  services.fail2ban = {
    enable = true;

    # Escalating bans: repeat offenders get longer bans (1h → 2h → 4h → ...).
    # Capped at maxtime so we never wedge ourselves forever.
    bantime-increment = {
      enable = true;
      maxtime = "168h";    # one week cap
      overalljails = true; # count repeat offences across all jails
    };

    jails = {
      # SSH protection with custom settings
      sshd.settings = {
        enabled = true;
        filter = "sshd";
        backend = "systemd";
        # Ban for 1 hour
        bantime = "1h";
        # Look back 10 minutes for failures
        findtime = "10m";
        # Ban after 5 failures
        maxretry = 5;
      };
    };
  };
}
