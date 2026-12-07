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
      test = false; # Cambia a true si quieres un mensaje en cada arranque
    };

    # CONFIGURACIÓN DE MONITORIZACIÓN:
    # -a: Monitoriza todo (Salud, Sectores reasignados, Fallos de búsqueda, etc.)
    # -n standby,q: No despiertes al disco si está durmiendo para hacer el check
    # -W 4,50,55: REGLA DE TEMPERATURA
    #    4: Avisa si sube 4°C de golpe
    #    50: Aviso (Warning) al llegar a 50°C
    #    55: Crítico (Error) al llegar a 55°C
    # -s: Tests automáticos (Corto: diario 02:00 AM | Largo: Sábados 03:00 AM)
    defaults.monitored = "-a -o on -S on -n standby,q -s (S/../.././02|L/../../6/03) -W 4,50,55 -m <nomailer> -M exec /run/current-system/sw/bin/notify-smart";
  };

  # Aseguramos que el script esté disponible en la ruta del sistema
  environment.systemPackages = [ notify-smart ];
}