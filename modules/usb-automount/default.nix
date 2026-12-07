{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.usb-automount;

  automountScript = pkgs.writeShellApplication {
    name = "usb-automount";

    runtimeInputs = with pkgs; [
      util-linux
      coreutils
      e2fsprogs
      ntfs3g
      dosfstools
      exfatprogs
      gawk
      lsof
      file
    ];

    text = builtins.readFile ./usb-automount.sh;
  };
in {
  options.services.usb-automount = {
    enable = mkEnableOption "USB Automount Service";

    mountPoint = mkOption {
      type = types.str;
      default = "/mnt";
      description = "Base directory for mounting USB drives";
    };

    user = mkOption {
      type = types.str;
      default = "root";
      description = "User owner of mounted filesystems (for FAT/NTFS)";
    };

    group = mkOption {
      type = types.str;
      default = "wheel";
      description = "Group owner of mounted filesystems (for FAT/NTFS)";
    };

    notifyCommand = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "/run/current-system/sw/bin/notify";
      description = "Absolute path of a notification command. The mount units do not have the system PATH.";
    };
  };

  config = mkIf cfg.enable {
    # Install the automount script and convenience commands
    environment.systemPackages = [
      automountScript

      # Convenience command: usb-eject <name>
      (pkgs.writeShellScriptBin "usb-eject" ''
        if [[ $EUID -ne 0 ]]; then
          exec sudo ${automountScript}/bin/usb-automount eject "''${1:-}" ${cfg.mountPoint}
        else
          exec ${automountScript}/bin/usb-automount eject "''${1:-}" ${cfg.mountPoint}
        fi
      '')

      # Convenience command: usb-list
      (pkgs.writeShellScriptBin "usb-list" ''
        exec ${automountScript}/bin/usb-automount list "" ${cfg.mountPoint}
      '')
    ];

    # udev rule to trigger automount on USB block device add/remove
    services.udev.extraRules = ''
      # USB Automount - trigger on block device add
      ACTION=="add", SUBSYSTEM=="block", ENV{ID_USB_DRIVER}=="usb-storage", ENV{DEVTYPE}=="partition", RUN+="${pkgs.systemd}/bin/systemctl --no-block start usb-automount@%k.service"
      ACTION=="add", SUBSYSTEM=="block", ENV{ID_USB_DRIVER}=="usb-storage", ENV{DEVTYPE}=="disk", KERNEL!="*[0-9]", RUN+="${pkgs.systemd}/bin/systemctl --no-block start usb-automount@%k.service"

      # USB Automount - trigger on block device remove
      ACTION=="remove", SUBSYSTEM=="block", ENV{ID_USB_DRIVER}=="usb-storage", RUN+="${pkgs.systemd}/bin/systemctl --no-block start usb-automount-cleanup@%k.service"
    '';

    # Systemd service for mounting
    systemd.services."usb-automount@" = {
      description = "USB Automount for %i";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = false;
        # Don't kill child processes (FUSE daemons like ntfs-3g)
        KillMode = "process";
        ExecStart = "${automountScript}/bin/usb-automount mount /dev/%i ${cfg.mountPoint} ${cfg.user} ${cfg.group}" +
          (if cfg.notifyCommand != null then " ${cfg.notifyCommand}" else "");
      };
    };

    # Systemd service for unmounting (cleanup on remove)
    systemd.services."usb-automount-cleanup@" = {
      description = "USB Automount Cleanup for %i";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${automountScript}/bin/usb-automount unmount /dev/%i ${cfg.mountPoint} ${cfg.user} ${cfg.group}" +
          (if cfg.notifyCommand != null then " ${cfg.notifyCommand}" else "");
      };
    };

    # Ensure mount base directory exists
    systemd.tmpfiles.rules = [
      "d ${cfg.mountPoint} 0755 root root -"
    ];

    # Ensure filesystem kernel modules are available
    # ntfs3 is the modern kernel driver (5.15+), faster than ntfs-3g FUSE
    boot.supportedFilesystems = [ "ntfs3" "ntfs" "exfat" "vfat" ];
  };
}
