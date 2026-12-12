{ config, lib, pkgs, ... }:

{
  # Digest-pinned images can look untagged even when we need them for rollback.
  systemd.services.podman-prune = {
    description = lib.mkForce "Remove old Konae and Immich proxy images";
    serviceConfig.ExecStart = lib.mkForce (pkgs.writeShellScript "prune-hoth-images" ''
      set -euo pipefail
      podman=${config.virtualisation.podman.package}/bin/podman
      "$podman" images --format '{{json .}}' | ${pkgs.jq}/bin/jq -sr -f ${./old-images.jq} |
        while read -r image; do
          "$podman" rmi --no-prune "$image"
        done
    '');
  };

  systemd.timers.hoth-disk-space = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "15min";
    };
  };

  systemd.services.hoth-disk-space = {
    description = "Notify Telegram when free space on / changes level";
    path = [ pkgs.coreutils pkgs.jq ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "hoth-disk-space";
      StateDirectoryMode = "0700";
      TimeoutStartSec = "60s";
    };
    script = ''
      export PATH="$PATH:/run/current-system/sw/bin"
    '' + builtins.readFile ./disk-space.sh;
  };
}
