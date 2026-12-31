{ config, pkgs, lib, ... }:

let
  # ZED runs every executable in zed.d whose name starts with an event subclass
  # or with "all-". This one filters the subclasses it reports.
  zedNotifier = pkgs.writeShellScript "all-telegram.sh" ''
    case "$ZEVENT_SUBCLASS" in
      scrub_finish) severity=success ;;
      statechange|data|io|checksum|scrub_errors|resilver_finish) severity=error ;;
      *) exit 0 ;;
    esac
    /run/current-system/sw/bin/notify \
      -t "ZFS $ZEVENT_SUBCLASS" \
      -s "$severity" \
      -m "Pool: $ZEVENT_POOL''${ZEVENT_VDEV_PATH:+
Device: $ZEVENT_VDEV_PATH}"
  '';

  tankLock = "${pkgs.util-linux}/bin/flock --no-fork /run/lock/tank-maintenance.lock";

  recoveryRecipient = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDnXSnUYzBAcEBLlbRwaiwHATTfdQEAqJJURN755MjxG";

  apps = config.services.podman-services;
  backupApp = pkgs.writeShellApplication {
    name = "backup-application";
    runtimeInputs = [ pkgs.age ];
    text = ''
      export TMPDIR=/var/tmp
      exec ${pkgs.python3}/bin/python3 ${../../modules/cold-backup/backup.py} \
        "$1" "$2" /etc/ssh/ssh_host_ed25519_key ${lib.escapeShellArg recoveryRecipient} "$3"
    '';
  };

  saveApp = name: source: lib.optionalString apps.${name}.enable ''
    ${lib.getExe backupApp} ${lib.escapeShellArg source} /mnt/tank/${name} ${name} || status=$?
  '';

  mirrorImmich = pkgs.writeShellApplication {
    name = "mirror-immich";
    runtimeInputs = with pkgs; [ util-linux zfs rsync gzip ];
    text = ''
      exec ${pkgs.python3}/bin/python3 ${../../modules/cold-backup/immich.py} \
        ${lib.escapeShellArg apps.immich.mediaLocation} \
        ${lib.escapeShellArg config.fileSystems."/mnt/docker".device} "$@"
    '';
  };

  backupVaultwarden = pkgs.writeShellApplication {
    name = "backup-vaultwarden";
    runtimeInputs = with pkgs; [ age coreutils gnutar gzip gnugrep sqlite systemd ];
    text = ''
      dataDir=$1
      backupDir=$2
      vaultwardenUnit=$3
      umask 077
      snapshot=$(mktemp -d /var/tmp/vaultwarden-backup.XXXXXXXX)
      pendingArchive=
      restartVaultwarden=false

      cleanup() {
        status=$?
        if "$restartVaultwarden"; then
          systemctl start "$vaultwardenUnit" || status=1
        fi
        if [[ -n "$pendingArchive" ]]; then
          rm -f -- "$pendingArchive" || status=1
        fi
        rm -rf -- "$snapshot" || status=1
        exit "$status"
      }

      trap cleanup EXIT
      trap 'exit 130' INT
      trap 'exit 143' TERM
      test -s "$dataDir/db.sqlite3"
      install -d -m 0700 -- "$backupDir"

      if systemctl is-active --quiet "$vaultwardenUnit"; then
        restartVaultwarden=true
        systemctl stop "$vaultwardenUnit"
      fi
      cp -a -- "$dataDir/." "$snapshot/"
      if "$restartVaultwarden"; then
        systemctl start "$vaultwardenUnit"
        restartVaultwarden=false
      fi

      test "$(sqlite3 -batch -readonly "$snapshot/db.sqlite3" 'PRAGMA quick_check;')" = ok
      pendingArchive=$(mktemp "$backupDir/.vaultwarden.XXXXXXXX")
      tar -C "$snapshot" --exclude=./db.sqlite3-shm -czf - . |
        age -R /etc/ssh/ssh_host_ed25519_key.pub \
          -r ${lib.escapeShellArg recoveryRecipient} > "$pendingArchive"
      age -d -i /etc/ssh/ssh_host_ed25519_key "$pendingArchive" |
        tar -tzf - | grep -Fx ./db.sqlite3 >/dev/null
      archive="$backupDir/vaultwarden-$(date -u +%Y%m%dT%H%M%S.%NZ).tar.gz.age"
      mv -T -- "$pendingArchive" "$archive"
      pendingArchive=
      printf 'Vaultwarden backup saved to %s\n' "$archive"
    '';
  };
in
{
  environment.systemPackages = with pkgs; [
    hdparm
  ];

  # Cold storage mountpoint: keep the directory present, but do NOT auto-mount.
  # The pool is intentionally kept exported most of the time to allow disk sleep.
  systemd.tmpfiles.rules = [
    "d /mnt/tank 0755 root root -"
    "d /var/lib/tank-backup 0700 root root -"
    "f /var/lib/tank-backup/installed 0600 root root -"
  ];

  # ═══════════════════════════════════════════════════════════════════════════
  # AVOID DISK-WAKING SERVICES
  # ═══════════════════════════════════════════════════════════════════════════

  services.locate.enable = lib.mkDefault false;
  services.fstrim.enable = lib.mkDefault false;

  environment.etc."zfs/zed.d/all-telegram.sh" = {
    source = zedNotifier;
    mode = "0755";
  };

  services.zfs.zed.settings = {
    ZED_NOTIFY_VERBOSE = "1";
  };

  environment.shellAliases = {
    tank-on  = "sudo zpool import tank";
    tank-off = "sudo zpool export tank";
    check-sleep = "sudo hdparm -C /dev/sd[a-z]"; # Quick look at the power state of every disk
  };

  # Weekly backup to cold storage
  systemd.services.backup-to-tank = {
    description = "Weekly backup of Immich, Vaultwarden, Caleon, Konae and copyparty shares to tank";
    unitConfig.RequiresMountsFor = [ "/mnt/docker" ];
    onFailure = [ "tank-failure@%n.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStartPost = "${pkgs.coreutils}/bin/touch /var/lib/tank-backup/last-success";
      ExecStart = let
        backupScript = pkgs.writeShellScript "backup-workflow" ''
          set -eu # Stop the script if anything fails

          importedTank=false
          cleanup() {
            status=$?
            if "$importedTank"; then
              ${pkgs.zfs}/bin/zpool export tank || status=1
            fi
            exit "$status"
          }
          trap cleanup EXIT
          trap 'exit 130' INT
          trap 'exit 143' TERM

          if ! ${pkgs.zfs}/bin/zpool list -H tank >/dev/null 2>&1; then
            ${pkgs.zfs}/bin/zpool import tank
            importedTank=true
          fi
          # On NixOS, importing a pool does not always auto-mount its datasets.
          # Also, if the dataset uses a legacy mountpoint, we need to mount it via mount(8).
          ${pkgs.zfs}/bin/zfs mount -a 2>/dev/null || true
          if ! ${pkgs.util-linux}/bin/mountpoint -q /mnt/tank; then
            ${pkgs.util-linux}/bin/mount -t zfs tank /mnt/tank 2>/dev/null || true
          fi

          case "$(${pkgs.util-linux}/bin/findmnt -rn -o SOURCE,FSTYPE --mountpoint /mnt/tank)" in
            "tank zfs"|"tank/"*" zfs") ;;
            *) echo "The tank pool is not mounted at /mnt/tank." >&2; exit 1 ;;
          esac

          status=0
          ${lib.optionalString config.services.podman-services.vaultwarden.enable ''
            ${lib.getExe backupVaultwarden} \
              ${lib.escapeShellArg config.services.podman-services.vaultwarden.dataDir} \
              /mnt/tank/vaultwarden podman-vaultwarden.service || status=$?
          ''}

          ${saveApp "caleon" apps.caleon.dataDir}
          ${saveApp "konae" apps.konae.copyDir}
          ${saveApp "copyparty" apps.copyparty.configDir}
          ${lib.getExe mirrorImmich} /mnt/tank/immich || status=$?
          exit "$status"
        '';
      in "${tankLock} ${backupScript}";
    };
  };

  systemd.timers.backup-to-tank = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Sun 04:00:00"; # Every Sunday at 4 AM
      Persistent = true;           # If the machine was off, run at the next boot
    };
  };

  systemd.services."tank-failure@" = {
    description = "Report a failed tank job";
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "1min";
      ExecStart = "${pkgs.writeShellScript "tank-alert" ''
        set -euo pipefail
        /run/current-system/sw/bin/notify -t "Error de copia o mantenimiento" -s error \
          -m "Revisa en scarif la unidad $1" | ${pkgs.jq}/bin/jq -e '.ok == true' >/dev/null
      ''} %i";
    };
  };

  systemd.services.tank-backup-age = {
    description = "Check time since last complete tank backup without accessing the pool";
    onFailure = [ "tank-failure@%n.service" ];
    startAt = "daily";
    serviceConfig.Type = "oneshot";
    script = ''
      cd /var/lib/tank-backup
      stamp=last-success
      if [ ! -e "$stamp" ]; then stamp=installed; fi
      age=$(( $(date +%s) - $(stat -c %Y "$stamp") ))
      if [ "$age" -lt 0 ] || [ "$age" -gt 691200 ]; then
        echo "No verified weekly backup in the last eight days." >&2
        exit 1
      fi
    '';
  };
  systemd.timers.tank-backup-age.timerConfig.Persistent = true;

  # Monthly scrub of cold storage
  services.zfs.autoScrub.enable = false;
  systemd.services.zfs-scrub-tank = {
    description = "Monthly ZFS scrub of the 32 TB RAID";
    onFailure = [ "tank-failure@%n.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = let
        scrubScript = pkgs.writeShellScript "monthly-scrub" ''
          set -eu
          echo "Starting monthly maintenance..."
          ${pkgs.zfs}/bin/zpool import tank
          trap '${pkgs.zfs}/bin/zpool export tank' EXIT

          # '-w' makes the script wait until the scrub finishes
          echo "Running scrub (this can take hours)..."
          ${pkgs.zfs}/bin/zpool scrub -w tank

          echo "Maintenance finished. Exporting pool..."
        '';
      in "${tankLock} ${scrubScript}";
    };
    # First Sunday of every month at 01:00 AM
    startAt = "Sun *-*-1..7 01:00:00";
  };
}
