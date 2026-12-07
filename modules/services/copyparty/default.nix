{ config, lib, pkgs, inputs, ... }:
let
  cfg = config.services.podman-services.copyparty;
  canWrite = cfg.accountAccess != "read-only";
  theme = pkgs.writeText "sensible-family.css" (
    builtins.readFile ./theme/icons.css + "\n" + builtins.readFile ./theme/family.css
  );
  programConfig = pkgs.writeText "copyparty.conf" (import ./program-config.nix {
    inherit (cfg) accountName publicDomain trustedProxyAddresses accountAccess;
  });
  backend = "http://127.0.0.1:${toString cfg.port}";
  publicRoutes = import ./share-routes.nix {
    upstream = backend;
    realIpHeader = "{http.request.header.X-Real-IP}";
  };
in {
  imports = [ ./public-proxy.nix ];

  options.services.podman-services.copyparty = {
    enable = lib.mkEnableOption "Private file browser with public expiring shares";
    image = lib.mkOption {
      type = lib.types.str;
      default = "copyparty/ac:1.20.26@sha256:b2054d65e05daa8982ca17c26b12b74315c0ce586a03ff9018a59c80731b9e19";
      description = "Version and digest of the official copyparty image";
    };
    configDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/docker/copyparty/config";
      description = "Persistent shares, sessions and indexes on the SSD";
    };
    mediaDir = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/media";
      description = "Root of the 2 TB disk shared by copyparty";
    };
    accountAccess = lib.mkOption {
      type = lib.types.enum [ "read-only" "upload" "admin" ];
      default = "read-only";
      description = "Private account access: read, read/upload, or full file management and administration";
    };
    accountsFile = lib.mkOption {
      type = lib.types.path;
      default = config.age.secrets.copyparty_accounts.path;
      description = "Runtime agenix file containing the copyparty accounts section";
    };
    accountsSecret = lib.mkOption {
      type = lib.types.path;
      default = "${inputs.secrets}/copyparty_accounts.age";
      description = "Encrypted accounts configuration, decrypted only on scarif";
    };
    accountName = lib.mkOption {
      type = lib.types.strMatching "[a-zA-Z0-9_-]+";
      default = "dbr";
      description = "Account allowed to browse the disk and create shares";
    };
    privateDomain = lib.mkOption {
      type = lib.types.str;
      default = "files.local.dbr.io";
      description = "Private browser hostname, reachable through Tailscale";
    };
    publicDomain = lib.mkOption {
      type = lib.types.str;
      default = "files.dbr.io";
      description = "Public hostname used when generating shared links";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 3923;
      description = "Loopback port of the container";
    };
    gatewayPort = lib.mkOption {
      type = lib.types.port;
      description = "Restricted HTTP gateway port on WireGuard";
    };
    wireguardAddress = lib.mkOption {
      type = lib.types.str;
      description = "Scarif address on WireGuard";
    };
    trustedPeer = lib.mkOption {
      type = lib.types.str;
      description = "Hoth address allowed to reach the public gateway";
    };
    installGuide = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install the download README at the disk root if no README exists";
    };
    trustedProxyAddresses = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "127.0.0.1/32" "10.88.0.1/32" ];
      description = "Loopback and Podman's bridge gateway, allowed to set X-Real-IP";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.services.caddy-proxy.enable;
      message = "Copyparty requires services.caddy-proxy.enable.";
    } {
      assertion = config.users.users.luke.uid == 1000 && config.users.groups.users.gid == 100;
      message = "Copyparty's container uses scarif's luke UID 1000 and users GID 100.";
    }];

    systemd.tmpfiles.rules = [ "d ${cfg.configDir} 0700 luke users - -" ];
    age.secrets.copyparty_accounts = {
      file = cfg.accountsSecret;
      owner = "luke";
      group = "users";
      mode = "0400";
    };
    virtualisation.oci-containers.containers.copyparty = {
      image = cfg.image;
      autoStart = true;
      user = "1000:100";
      ports = [ "127.0.0.1:${toString cfg.port}:3923" ];
      volumes = [
        "${cfg.configDir}:/state"
        "${cfg.mediaDir}:/media${lib.optionalString (!canWrite) ":ro"}"
        "${programConfig}:/cfg/copyparty.conf:ro"
        "${cfg.accountsFile}:/cfg/accounts.conf:ro"
        "${theme}:/theme/sensible-family.css:ro"
        "${./theme/archivos.js}:/theme/archivos.js:ro"
      ];
      environment.XDG_CONFIG_HOME = "/state";
      extraOptions = [ "--cap-drop=ALL" "--security-opt=no-new-privileges" ];
    };
    systemd.services.podman-copyparty = {
      after = lib.optional cfg.installGuide "copyparty-guide.service"
        ++ lib.optional canWrite "copyparty-media-access.service";
      requires = lib.optional cfg.installGuide "copyparty-guide.service"
        ++ lib.optional canWrite "copyparty-media-access.service";
      unitConfig.RequiresMountsFor = [ cfg.mediaDir cfg.configDir ];
    };
    systemd.services.copyparty-media-access = lib.mkIf canWrite {
      description = "Grant the copyparty user upload access at the disk root";
      unitConfig.RequiresMountsFor = [ cfg.mediaDir ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        ${pkgs.acl}/bin/setfacl -m u:1000:rwx,d:u:1000:rwx ${lib.escapeShellArg cfg.mediaDir}
      '';
    };
    systemd.services.copyparty-guide = lib.mkIf cfg.installGuide {
      description = "Install the family download guide without overwriting an existing README";
      unitConfig.RequiresMountsFor = [ cfg.mediaDir ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        guide=${lib.escapeShellArg "${cfg.mediaDir}/README.md"}
        if [ ! -e "$guide" ] && [ ! -L "$guide" ]; then
          ${pkgs.coreutils}/bin/install -m 0444 ${./family-README.md} "$guide"
        fi
      '';
    };

    services.caddy-proxy.virtualHosts.${cfg.privateDomain}.extraConfig = ''
      @tailscale remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
      handle @tailscale {
        reverse_proxy ${backend} {
          header_up X-Real-IP {remote_host}
        }
      }
      handle {
        respond 403
      }
    '';

    services.caddy.virtualHosts."http://${cfg.wireguardAddress}:${toString cfg.gatewayPort}".extraConfig = ''
      bind ${cfg.wireguardAddress}
      @untrusted not remote_ip ${cfg.trustedPeer}
      handle @untrusted {
        respond 403
      }
      ${publicRoutes}
    '';
    systemd.services.caddy.after = [ "wireguard-wg0.service" ];
    networking.firewall.interfaces.wg0.allowedTCPPorts = [ cfg.gatewayPort ];
  };
}
