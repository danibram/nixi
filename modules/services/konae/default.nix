# Konae installation — Kernel with owners, MCP and project list.
# Caddy fronts the public hosts; this container binds on the host network so
# KONAE_TRUSTED_PROXIES=127.0.0.1 matches the peer Caddy uses.
{ config, lib, ... }:

let
  cfg = config.services.podman-services.konae;
in
{
  options.services.podman-services.konae = {
    enable = lib.mkEnableOption "Konae installation (ghcr.io/danibram/konae)";

    image = lib.mkOption {
      type = lib.types.str;
      default = "ghcr.io/danibram/konae:0.2.0";
      description = "Konae container image. Pin to a release tag.";
    };

    socketActivation = lib.mkEnableOption "the inherited loopback listener for compatible Konae images";

    editorDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Host directory containing the installed editor index and versioned assets.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8787;
      description = "Port Konae listens on (host network; keep it off the public firewall).";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = "konae.es";
      description = "KONAE_DOMAIN — app.<domain> for MCP/editor origin, *.<domain> for apps.";
    };

    publicOrigin = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "https://app.example.com";
      description = ''
        KONAE_PUBLIC_ORIGIN, the editor and owner MCP origin. Null derives
        app.<domain>. Set it to keep the editor on another domain than the apps.
      '';
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/konae";
      description = "Host directory mounted at /data (KONAE_DATA_DIR).";
    };

    copyDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/konae-copies";
      description = "Host directory for scheduled copies. Must sit outside dataDir.";
    };

    environmentFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        Env file with secrets. At minimum:
          KONAE_SETUP_KEY=<long random>
          KONAE_MAIL_SECRET=<at least 32 characters>
      '';
    };

    accountVerification = lib.mkOption {
      type = lib.types.enum [ "local" "required" ];
      default = "local";
      description = "KONAE_ACCOUNT_VERIFICATION. Use required once a real mail transport is set.";
    };

    fileMaxBytes = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      example = 12582912;
      description = "KONAE_FILE_MAX_BYTES, the largest file an app may hold. Null keeps the Kernel's 2 MiB.";
    };

    filesQuotaBytes = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      example = 536870912;
      description = ''
        KONAE_FILES_QUOTA_BYTES, the bytes of files one Deployment may hold, for
        every app on this installation. Null keeps the Kernel's 20 MiB.
      '';
    };

    mailTransport = lib.mkOption {
      type = lib.types.enum [ "development" "resend" "smtp" ];
      default = "development";
      description = "KONAE_MAIL_TRANSPORT. development writes mailbox.jsonl under dataDir.";
    };

    restartTriggers = lib.mkOption {
      type = lib.types.listOf lib.types.unspecified;
      default = [ ];
      example = lib.literalExpression ''[ (builtins.hashFile "sha256" config.age.secrets.konae_env.file) ]'';
      description = ''
        Values that restart the container when they change. environmentFile is
        a runtime path that stays the same when its secret changes, so the unit
        does not change and NixOS keeps the old container running.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(cfg.socketActivation || cfg.editorDir != null)
          || !lib.hasPrefix "ghcr.io/danibram/konae:0.19.0@" cfg.image;
        message = "Upgrade the bundled 0.19.0 image before enabling the inherited listener or external editor.";
      }
      {
        assertion = cfg.editorDir == null || (
          lib.hasPrefix "/" cfg.editorDir
          && lib.all (dir: !lib.hasPrefix "${dir}/" "${cfg.editorDir}/"
            && !lib.hasPrefix "${cfg.editorDir}/" "${dir}/") [ cfg.dataDir cfg.copyDir ]
        );
        message = "The external editor must use its own directory outside data and copies.";
      }
      {
        assertion = cfg.copyDir != cfg.dataDir
          && !lib.hasPrefix "${cfg.dataDir}/" cfg.copyDir;
        message = "services.podman-services.konae.copyDir must be outside dataDir.";
      }
    ];

    # Image runs as uid 10001 (konae). Entrypoint chowns /data when started as root.
    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0700 10001 10001 -"
      "d ${cfg.copyDir} 0700 10001 10001 -"
    ];

    virtualisation.oci-containers.containers.konae = {
      image = cfg.image;
      autoStart = true;

      # Host network: Caddy on the same host peers as 127.0.0.1, which matches
      # KONAE_TRUSTED_PROXIES. Port 8787 stays closed on the public firewall.
      extraOptions = [
        "--network=host"
        "--security-opt=no-new-privileges:true"
      ] ++ lib.optional cfg.socketActivation "--preserve-fds=1";

      volumes = [
        "${cfg.dataDir}:/data"
        "${cfg.copyDir}:/copies"
      ] ++ lib.optional (cfg.editorDir != null) "${cfg.editorDir}:/editor:ro";

      environment = {
        KONAE_BIND = "127.0.0.1";
        KONAE_COPY_DIR = "/copies";
        KONAE_DOMAIN = cfg.domain;
        KONAE_TRUSTED_PROXIES = "127.0.0.1";
        KONAE_MAIL_TRANSPORT = cfg.mailTransport;
      }
      // lib.optionalAttrs cfg.socketActivation { KONAE_LISTEN_FD = "3"; }
      // lib.optionalAttrs (cfg.editorDir != null) { KONAE_EDITOR_DIR = "/editor"; }
      // lib.optionalAttrs (cfg.port != 8787) { KONAE_KERNEL_PORT = toString cfg.port; }
      // lib.optionalAttrs (cfg.domain == "localhost") { KONAE_SCHEME = "https"; }
      // lib.optionalAttrs (cfg.accountVerification != "local") {
        KONAE_ACCOUNT_VERIFICATION = cfg.accountVerification;
      }
      // lib.optionalAttrs (cfg.publicOrigin != null) { KONAE_PUBLIC_ORIGIN = cfg.publicOrigin; }
      // lib.optionalAttrs (cfg.fileMaxBytes != null) { KONAE_FILE_MAX_BYTES = toString cfg.fileMaxBytes; }
      // lib.optionalAttrs (cfg.filesQuotaBytes != null) { KONAE_FILES_QUOTA_BYTES = toString cfg.filesQuotaBytes; };

      environmentFiles = [ cfg.environmentFile ];
    };

    systemd.sockets.podman-konae = lib.mkIf cfg.socketActivation {
      wantedBy = [ "sockets.target" ];
      listenStreams = [ "127.0.0.1:${toString cfg.port}" ];
      socketConfig = {
        Accept = false;
        Backlog = 128;
        Service = "podman-konae.service";
      };
    };

    systemd.services.podman-konae = {
      restartTriggers = cfg.restartTriggers;
      requires = lib.optional cfg.socketActivation "podman-konae.socket";
      after = lib.optional cfg.socketActivation "podman-konae.socket";
      # Five clean handoffs in ten seconds can trip systemd's default and stop the socket.
      startLimitIntervalSec = lib.mkIf cfg.socketActivation 10;
      startLimitBurst = lib.mkIf cfg.socketActivation 15;
      serviceConfig = lib.mkIf cfg.socketActivation {
        Sockets = "podman-konae.socket";
      };
    };
  };
}
