{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.telegram-notify;
in {
  options.services.telegram-notify = {
    enable = mkEnableOption "Telegram Notification Service";
    apiKeyFile = mkOption { type = types.path; };
    chatIdFile = mkOption { type = types.path; };
    commandName = mkOption { type = types.str; default = "tg-send"; };
    hostName = mkOption { type = types.str; default = "NO_HOST_NAME"; };
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = cfg.commandName;

        runtimeInputs = [ pkgs.curl pkgs.coreutils ];

        text = ''
          # Inyectamos las variables que el script espera
          export TG_API_KEY_FILE="${cfg.apiKeyFile}"
          export TG_CHAT_ID_FILE="${cfg.chatIdFile}"
          export CURL="${pkgs.curl}/bin/curl"
          export HOST_NAME="${cfg.hostName}"
        '' + (builtins.readFile ./telegram-notify.sh);
      })
    ];
  };
}