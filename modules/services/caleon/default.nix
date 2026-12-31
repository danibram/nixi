# caleon - local web UI + Prometheus exporter for the SOREL °CALEON thermostat
# https://github.com/danibram/caleon
{ config, lib, pkgs, ... }:

let
  cfg = config.services.podman-services.caleon;
in
{
  options.services.podman-services.caleon = {
    enable = lib.mkEnableOption "caleon thermostat server";

    weeklyReport = lib.mkEnableOption "Weekly Caleon summary through notify";

    telegramAlerts = lib.mkEnableOption "Telegram alerts for Caleon availability and heating";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8088;
      description = "Loopback port for the web UI and /metrics (Caddy fronts it)";
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "ghcr.io/danibram/caleon:0.1.6";
      description = "Docker image for caleon";
    };

    thermostatHost = lib.mkOption {
      type = lib.types.str;
      example = "10.0.0.101";
      description = ''
        Fixed IP of the thermostat. Broadcast discovery would need host
        networking and a firewall hole for the broadcast replies; a fixed IP
        works from the default bridge network through NAT.
      '';
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/docker/caleon";
      description = "settings.json, history.sqlite and backups/. Keep it off the HDD pool: it writes every poll.";
    };

    pollSeconds = lib.mkOption {
      type = lib.types.int;
      default = 60;
      description = "How often the thermostat is read and a sample stored";
    };

    timeZone = lib.mkOption {
      type = lib.types.str;
      default = config.time.timeZone;
      defaultText = lib.literalExpression "config.time.timeZone";
      description = "TZ for the server log and the backup schedule";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.timers.caleon-monitor = lib.mkIf cfg.telegramAlerts {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "1min";
        AccuracySec = "2s";
      };
    };

    systemd.services.caleon-monitor = lib.mkIf cfg.telegramAlerts {
      description = "Check Caleon readings and send Telegram alerts";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.python3}/bin/python3 -B ${./.}/monitor.py ${toString cfg.port}"
          + lib.optionalString cfg.weeklyReport " ${cfg.dataDir}/history.sqlite";
        StateDirectory = "caleon-monitor";
        StateDirectoryMode = "0700";
        TimeoutStartSec = "40s";
        UMask = "0077";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
      };
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0750 root root -"
    ];

    virtualisation.oci-containers.containers.caleon = {
      image = cfg.image;
      autoStart = true;

      # Loopback only: the UI has no auth and writes to the heating.
      ports = [ "127.0.0.1:${toString cfg.port}:8088" ];

      volumes = [ "${cfg.dataDir}:/data" ];

      environment = {
        BIND = "0.0.0.0:8088";
        TZ = cfg.timeZone;
        CALEON_HOST = cfg.thermostatHost;
        POLL_SECONDS = toString cfg.pollSeconds;
        PROMETHEUS = "1";
      };
    };
  };
}
