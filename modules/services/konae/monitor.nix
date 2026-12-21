{ config, lib, pkgs, ... }:
let
  external = config.networking.hostName == "scarif";
  mode = if external then "external" else "logs";
in {
  systemd.timers.konae-monitor = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "15s";
      OnUnitActiveSec = "30s";
      AccuracySec = "1s";
    };
  };

  systemd.services.konae-monitor = {
    description = "Check Konae access, writes and copies";
    after = [ "network-online.target" ];
    path = [ pkgs.curl pkgs.systemd ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.python3}/bin/python3 ${./monitor.py} ${mode}";
      StateDirectory = "konae-monitor";
      StateDirectoryMode = "0700";
      TimeoutStartSec = "29s";
      UMask = "0077";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
    } // lib.optionalAttrs external {
      LoadCredential = "account:/var/lib/konae-probe-credentials/account";
    };
  };
}
