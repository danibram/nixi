{ config, pkgs, inputs, ... }:

{
  # Samba password from agenix
  age.secrets.samba_password = {
    file = "${inputs.secrets}/samba_password.age";
    mode = "0400";
  };

  services.samba = {
    enable = true;
    # Firewall ports managed in firewall.nix

    settings = {
      # Global settings
      global = {
        "workgroup" = "WORKGROUP";
        "server string" = "Scarif RAID Storage";
        "netbios name" = "scarif";

        # Security: require authentication
        "security" = "user";
        "map to guest" = "never";

        # Optimization
        "socket options" = "TCP_NODELAY IPTOS_LOWDELAY";
        "min receivefile size" = "16384";
        "use sendfile" = "yes";
      };

      # Authenticated share
      "media" = {
        "path" = "/mnt/media";
        "browseable" = "yes";
        "read only" = "no";
        "guest ok" = "no";
        "valid users" = "luke";
        "write list" = "luke";
        "create mask" = "0664";
        "directory mask" = "0775";
        "force user" = "luke";
        "force group" = "users";
      };
    };
  };

  # Set Samba password on boot from agenix secret
  systemd.services.samba-password-setup = {
    description = "Set Samba password from agenix";
    after = [ "samba-smbd.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      PASSWORD=$(cat ${config.age.secrets.samba_password.path})
      (echo "$PASSWORD"; echo "$PASSWORD") | ${pkgs.samba}/bin/smbpasswd -s -a luke
    '';
  };

  # Avahi for network discovery
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    settings.publish = {
      disable-publishing = false;
      disable-user-service-publishing = false;
      publish-addresses = true;
    };
  };
}