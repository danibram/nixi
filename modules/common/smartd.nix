{ config, pkgs, ... }:

let
  # Script que envía la alerta a Telegram usando tu comando 'notify'
  notify-smart = pkgs.writeShellScriptBin "notify-smart" ''
    # Variables exportadas por smartd
    DEV="''${SMARTD_DEVICE:-"Desconocido"}"
    SUBJECT="''${SMARTD_SUBJECT:-"Aviso SMART"}"
    MSG="''${SMARTD_MESSAGE:-"Sin detalles"}"
    FAILTYPE="''${SMARTD_FAILTYPE:-"Unknown"}"

    # Mapeo de iconos y severidad según el fallo
    case "$FAILTYPE" in
      "Health")      ICON="💀"; SEV="error" ;;   # Fallo inminente
      "Usage")       ICON="🌡️"; SEV="warning" ;; # Temperatura o desgaste
      "SelfTest")    ICON="🔍"; SEV="error" ;;   # Fallo en test interno
      "ErrorCount")  ICON="⚠️"; SEV="warning" ;; # Sectores reasignados
      "EmailTest")   ICON="✅"; SEV="success" ;; # Test de notificación
      *)             ICON="🔔"; SEV="warning" ;;
    esac

    # Construcción del mensaje con formato para Telegram
    MESSAGE=$(printf "%s <b>SMART • %s</b>\n<b>Disco:</b> %s\n<b>Evento:</b> %s\n\n<pre>%s</pre>" \
              "$ICON" "${config.networking.hostName}" "$DEV" "$SUBJECT" "$MSG")

    # Envío a través de tu módulo de notificaciones
    /run/current-system/sw/bin/notify \
      -t "Alerta de Almacenamiento" \
      -s "$SEV" \
      -m "$MESSAGE"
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