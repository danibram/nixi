# Paperless-ngx document management service
{ config, lib, ... }:

with lib;

let
  cfg = config.services.podman-services.paperless;
in {
  options.services.podman-services.paperless = {
    enable = mkEnableOption "Paperless-ngx document management";
    domain = mkOption {
      type = types.str;
      description = "Hostname used by Caddy and Paperless.";
    };
    passwordFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "Path to Paperless admin password file";
    };
    user = mkOption {
      type = types.str;
      default = "luke";
      description = "User for Paperless service";
    };
    mediaDir = mkOption {
      type = types.str;
      default = "/mnt/docker/paperless/media";
      description = "Media directory for Paperless (processed documents)";
    };
    consumptionDir = mkOption {
      type = types.str;
      default = "/mnt/docker/paperless/import";
      description = "Consumption/import directory for Paperless";
    };
  };

  config = mkIf cfg.enable {
    # Create Paperless user data directories
    systemd.tmpfiles.rules = [
      "d ${cfg.mediaDir} 0755 ${cfg.user} users -"
      "d ${cfg.consumptionDir} 0755 ${cfg.user} users -"
    ];

    services.paperless = {
      enable = true;
      address = "0.0.0.0";  # Escuchar en todas las interfaces
      port = 8000;
      passwordFile = cfg.passwordFile;
      user = cfg.user;
      mediaDir = cfg.mediaDir;
      consumptionDir = cfg.consumptionDir;
      consumptionDirIsPublic = true;
      settings = {
        # Must match the public origin or Django rejects logins with CSRF 403.
        PAPERLESS_URL = "https://${cfg.domain}";
        # Extra origins for direct-IP access (bypassing Caddy).
        PAPERLESS_CSRF_TRUSTED_ORIGINS = "https://${cfg.domain},http://10.0.0.2:8000,http://localhost:8000";
        PAPERLESS_ALLOWED_HOSTS = "${cfg.domain},10.0.0.2,localhost";
        PAPERLESS_OCR_LANGUAGE = "eng+spa";
        PAPERLESS_TIME_ZONE = "Europe/Madrid";
      };
    };
  };
}
