{ config, lib, pkgs, ... }:

let
  cfg = config.services.podman-services.immich-public-proxy;
  yamlFormat = pkgs.formats.yaml { };
  configFile = yamlFormat.generate "immich-public-proxy-config.yaml" cfg.settings;
in
{
  options.services.podman-services.immich-public-proxy = {
    enable = lib.mkEnableOption "Immich Public Proxy (share albums publicly)";

    image = lib.mkOption {
      type = lib.types.str;
      default = "ghcr.io/danibram/immich-proxy-go:1.17.0";
      description = "Container image. Pin to a tag/digest in production.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3000;
      description = "Host port to bind on 127.0.0.1 (Caddy fronts this).";
    };

    cookieSecretFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        Path to an env-file containing IPP_COOKIE_SECRET=<32-byte hex>.
        Kept out of `settings` so it never lands in the world-readable Nix store.
      '';
    };

    settings = lib.mkOption {
      type = yamlFormat.type;
      default = { };
      example = lib.literalExpression ''
        {
          immich.url = "http://10.200.200.2:2283";
          proxy = {
            port = 3000;
            public_url = "https://photos.example.com";
          };
          options = {
            allow_download = true;
            show_metadata = true;
          };
          security = {
            rate_limit = 1000;
            password_rate_limit = 5;
            max_upload_size = 100;
            allowed_origins = [ "https://photos.example.com" ];
            enable_hsts = false;
            hotlink_protection = false;
          };
          analytics.posthog = {
            enabled = false;
            api_key = "";
            host = "https://us.i.posthog.com";
            disable_session_recording = true;
            autocapture = false;
          };
        }
      '';
      description = ''
        Full proxy configuration. Rendered to /app/config.yaml inside the
        container; the proxy (Viper-based) reads it at startup. Env vars
        still override individual keys (IPP_*); we only use that for the
        cookie secret via `cookieSecretFile`.
        See config.yaml in the immich-public-proxy repo for available keys.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers.immich-public-proxy = {
      image = cfg.image;
      autoStart = true;

      ports = [ "127.0.0.1:${toString cfg.port}:3000" ];

      volumes = [
        "${configFile}:/app/config.yaml:ro"
      ];

      environmentFiles = [ cfg.cookieSecretFile ];
    };
  };
}
