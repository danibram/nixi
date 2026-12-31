# Vaultwarden - Bitwarden-compatible password manager
{ config, lib, ... }:

let
  cfg = config.services.podman-services.vaultwarden;
in
{
  options.services.podman-services.vaultwarden = {
    enable = lib.mkEnableOption "Vaultwarden password manager";

    port = lib.mkOption {
      type = lib.types.int;
      default = 8222;
      description = "Host port to expose Vaultwarden on";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = "https://vw.dbr.io";
      description = "Public domain URL for Vaultwarden";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/vaultwarden";
      description = "Directory to store Vaultwarden data";
    };

    signupsAllowed = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Allow new user signups";
    };

    adminTokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Path to file containing admin token (optional)";
    };
  };

  config = lib.mkIf cfg.enable {
    # Ensure data directory exists
    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0700 root root -"
    ];

    virtualisation.oci-containers.containers.vaultwarden = {
      image = "vaultwarden/server:1.38.0@sha256:56a42f2a8c00a9cdc4ba9e4bcbbe752799d2fa602544b380aa487ca1013ff950";
      autoStart = true;

      ports = [
        # Bind to loopback only — only Caddy reaches this.
        "127.0.0.1:${toString cfg.port}:80"
      ];

      volumes = [
        "${cfg.dataDir}:/data"
      ];

      environment = {
        WEBSOCKET_ENABLED = "true";
        SIGNUPS_ALLOWED = if cfg.signupsAllowed then "true" else "false";
        DOMAIN = cfg.domain;
      };

      # Admin token via environment file if provided
      environmentFiles = lib.optional (cfg.adminTokenFile != null) cfg.adminTokenFile;

      extraOptions = [
        "--security-opt=no-new-privileges:true"
      ];
    };
  };
}
