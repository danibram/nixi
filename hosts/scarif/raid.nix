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

  backupVaultwarden = pkgs.writeShellApplication {
    name = "backup-vaultwarden";
    runtimeInputs = with pkgs; [ age coreutils gnutar gzip sqlite systemd ];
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
          -r 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDnXSnUYzBAcEBLlbRwaiwHATTfdQEAqJJURN755MjxG' > "$pendingArchive"
      archive="$backupDir/vaultwarden-$(date -u +%Y%m%dT%H%M%S.%NZ).tar.gz.age"
      mv -T -- "$pendingArchive" "$archive"
      pendingArchive=
      printf 'Copia de Vaultwarden guardada en %s\n' "$archive"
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
    check-sleep = "sudo hdparm -C /dev/sd[a-z]"; # Un vistazo rápido al estado de todos
  };

  # Backup semanal a la cold storage
  systemd.services.backup-to-tank = {
    description = "Copia semanal de Immich y Vaultwarden en tank";
    serviceConfig = {
      Type = "oneshot";
      # Definimos el script de forma declarativa
      ExecStart = let
        backupScript = pkgs.writeShellScript "backup-workflow" ''
          set -eu # Detener el script si algo falla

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
            *) echo "El pool tank no está montado en /mnt/tank." >&2; exit 1 ;;
          esac

          status=0
          ${lib.optionalString config.services.podman-services.vaultwarden.enable ''
            ${lib.getExe backupVaultwarden} \
              ${lib.escapeShellArg config.services.podman-services.vaultwarden.dataDir} \
              /mnt/tank/vaultwarden podman-vaultwarden.service || status=$?
          ''}

          ${pkgs.rsync}/bin/rsync -av --delete /mnt/docker/immich/ /mnt/tank/immich/ || status=$?
          exit "$status"
        '';
      in "${tankLock} ${backupScript}";
    };
  };

  systemd.timers.backup-to-tank = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Sun 04:00:00"; # Todos los domingos a las 4 AM
      Persistent = true;           # Si el PC estaba apagado, lo hace al encenderlo
    };
  };

  # Mensual scrub a la cold storage
  services.zfs.autoScrub.enable = false;
  systemd.services.zfs-scrub-tank = {
    description = "Mantenimiento Mensual ZFS (Scrub) para el RAID de 32TB";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = let
        scrubScript = pkgs.writeShellScript "monthly-scrub" ''
          echo "Iniciando mantenimiento mensual..."
          ${pkgs.zfs}/bin/zpool import tank

          # Lanzamos el scrub y usamos '-w' para que el script ESPERE a que termine
          echo "Realizando SCRUB (esto puede tardar horas)..."
          ${pkgs.zfs}/bin/zpool scrub -w tank

          echo "Mantenimiento finalizado. Exportando pool..."
          ${pkgs.zfs}/bin/zpool export tank
        '';
      in "${tankLock} ${scrubScript}";
    };
    # Lo programamos, por ejemplo, el primer domingo de cada mes a las 01:00 AM
    startAt = "Sun *-*-1..7 01:00:00";
  };
}
