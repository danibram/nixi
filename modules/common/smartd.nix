{ config, pkgs, ... }:

let
  # smartd runs this with SMARTD_* variables describing the problem.
  notify-smart = pkgs.writeShellScriptBin "notify-smart" ''
    case "''${SMARTD_FAILTYPE:-}" in
      Health|SelfTest) severity=error ;;
      EmailTest) severity=success ;;
      *) severity=warning ;;
    esac
    /run/current-system/sw/bin/notify \
      -t "SMART ''${SMARTD_FAILTYPE:-warning} on ''${SMARTD_DEVICE:-unknown disk}" \
      -s "$severity" \
      -m "''${SMARTD_SUBJECT:-}
''${SMARTD_MESSAGE:-No details}"
  '';
in
{
  services.smartd = {
    enable = true;
    autodetect = true;

    extraOptions = [ "-i 7200" ];

    notifications = {
      mail.enable = false;
      test = false; # Set to true for a message on every boot
    };

    # Monitoring flags:
    # -a: monitor everything (health, reallocated sectors, seek errors, etc.)
    # -n standby,q: do not wake a sleeping disk to run the check
    # -W 4,50,55: temperature rule
    #    4: report a jump of 4°C between checks
    #    50: warning at 50°C
    #    55: critical at 55°C
    # -s: self-tests (short: daily 02:00 AM | long: Saturdays 03:00 AM)
    defaults.monitored = "-a -o on -S on -n standby,q -s (S/../.././02|L/../../6/03) -W 4,50,55 -m <nomailer> -M exec /run/current-system/sw/bin/notify-smart";
  };

  # Put the script on the system PATH
  environment.systemPackages = [ notify-smart ];
}