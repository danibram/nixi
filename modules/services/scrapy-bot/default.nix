# Scrapy Bot - Slack bot service
{ config, lib, ... }:

let
  cfg = config.services.podman-services.scrapy-bot;
in
{
  options.services.podman-services.scrapy-bot = {
    enable = lib.mkEnableOption "Scrapy Slack bot";

    port = lib.mkOption {
      type = lib.types.int;
      default = 4000;
      description = "Host port to expose Scrapy bot on";
    };

    image = lib.mkOption {
      type = lib.types.str;
      default = "rg.fr-par.scw.cloud/ddbr/dbr-scrapy-bot:v45";
      description = "Docker image for Scrapy bot";
    };

    environmentFile = lib.mkOption {
      type = lib.types.path;
      description = "Path to environment file with secrets (CLIENT_ID, CLIENT_SECRET, etc.)";
    };
  };

  config = lib.mkIf cfg.enable {
    virtualisation.oci-containers.containers.scrapy-bot = {
      image = cfg.image;
      autoStart = true;

      ports = [
        # Bind to loopback — Caddy is the only client. Slack reaches Caddy
        # publicly via https://sb.dbr.io, not the container directly.
        "127.0.0.1:${toString cfg.port}:4000"
      ];

      environmentFiles = [ cfg.environmentFile ];
    };
  };
}
