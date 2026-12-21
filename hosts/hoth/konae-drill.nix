{ config, pkgs, ... }:
{
  systemd.timers.konae-drill = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "Sun *-*-* 04:45:00";
  };

  systemd.services.konae-drill = {
    description = "Verify the latest complete Konae directory copy in isolated MinIO";
    path = with pkgs; [ coreutils curl gawk jq ];
    onFailure = [ "konae-drill-alert.service" ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "konae-drill";
      StateDirectoryMode = "0700";
      TimeoutStartSec = "22min";
      UMask = "0077";
      Nice = 10;
      EnvironmentFile = [
        config.age.secrets.konae_env.path
        config.age.secrets.konae_storage.path
      ];
    };
    script = builtins.readFile ./konae-drill.sh;
  };

  systemd.services.konae-drill-alert = {
    serviceConfig.Type = "oneshot";
    script = ''
      /run/current-system/sw/bin/notify -t Konae -s error \
        -m "Ha fallado la verificación aislada de la copia local. Revisa konae-drill.service." >/dev/null
    '';
  };
}
