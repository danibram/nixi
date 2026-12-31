# Caddy reverse proxy with Cloudflare DNS challenge (via security.acme)
{ config, lib, pkgs, ... }:

let
  cfg = config.services.caddy-proxy;
in
{
  options.services.caddy-proxy = {
    enable = lib.mkEnableOption "Caddy reverse proxy with Cloudflare DNS challenge";

    email = lib.mkOption {
      type = lib.types.str;
      example = "admin@example.org";
      description = "Email for ACME certificate registration";
    };

    baseDomain = lib.mkOption {
      type = lib.types.str;
      example = "example.com";
      description = "Base domain for wildcard certificate (e.g., example.com for *.example.com)";
    };

    extraAcmeDomains = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          cloudflareApiTokenFile = lib.mkOption {
            type = lib.types.nullOr lib.types.externalPath;
            default = null;
            description = ''
              Env file with CF_DNS_API_TOKEN for this zone. Null reuses
              services.caddy-proxy.cloudflareApiTokenFile. Use a separate
              file when the domain lives in another Cloudflare account.
            '';
          };
        };
      });
      default = { };
      example = lib.literalExpression ''
        {
          "example.org" = {
            cloudflareApiTokenFile = config.age.secrets.extra_zone_dns_token.path;
          };
        }
      '';
      description = ''
        Extra domains that each get a DNS-01 cert for the apex and *.domain,
        plus HTTP→HTTPS redirects. Virtual hosts that need one of these certs
        set useACMEHost to that domain name.
      '';
    };

    cloudflareApiTokenFile = lib.mkOption {
      type = lib.types.externalPath;
      description = "Path to file containing Cloudflare API token (with CF_DNS_API_TOKEN=...)";
    };

    trustedProxies = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "173.245.48.0/20" "103.21.244.0/22" ];
      description = ''
        CIDR ranges of trusted upstream proxies. When non-empty, Caddy reads
        the real client IP from the CF-Connecting-IP header. Critical when
        sitting behind Cloudflare — otherwise access logs and fail2ban see
        only Cloudflare IPs.
      '';
    };

    logAccess = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        If true, write per-vhost JSON access logs to /var/log/caddy/<host>.log.
        Used by fail2ban filters (e.g. vaultwarden, caddy-scan jails).
      '';
    };

    metrics = {
      enable = lib.mkEnableOption ''
        Prometheus metrics per virtual host (requests, status codes, bytes,
        latency) on a separate plain-HTTP listener at /metrics
      '';

      port = lib.mkOption {
        type = lib.types.port;
        default = 9180;
        description = "Metrics port. Without a firewall interface, Caddy binds to loopback.";
      };

      allowFrom = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "127.0.0.1/32" "::1/128" ];
        example = [ "10.42.0.0/24" ];
        description = "CIDR ranges allowed to read the metrics. Caddy answers 403 to everyone else.";
      };

      firewallInterface = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "wg0";
        description = "Interface on which the firewall opens the metrics port. Null keeps it closed.";
      };
    };

    firewallInterfaces = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      example = [ "enp7s0" "tailscale0" ];
      description = "Interfaces on which the firewall opens 80 and 443. Null opens them on every interface.";
    };

    virtualHosts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          serverAliases = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [];
            description = "Additional server names";
          };
          useACMEHost = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = ''
              ACME certificate name to use. Null means services.caddy-proxy.baseDomain.
              Must match baseDomain or an entry in extraAcmeDomains.
            '';
          };
          proxyPass = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Backend URL to proxy to (e.g., http://127.0.0.1:8080)";
          };
          extraConfig = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Additional Caddyfile configuration";
          };
          basicAuth = lib.mkOption {
            type = lib.types.nullOr (lib.types.attrsOf lib.types.str);
            default = null;
            description = "Basic auth users (username = bcrypt_hashed_password). Generate with: caddy hash-password";
          };
        };
      });
      default = {};
      description = "Virtual hosts configuration";
    };
  };

  config = lib.mkIf cfg.enable (
  let
    extraDomainNames = lib.attrNames cfg.extraAcmeDomains;
    acmeDomains = [ cfg.baseDomain ] ++ extraDomainNames;
  in
  {
    # ACME certificates via Cloudflare DNS challenge (base + extras).
    security.acme = {
      acceptTerms = true;
      defaults.email = cfg.email;
      certs = lib.listToAttrs (map (domain: {
        name = domain;
        value = {
          domain = domain;
          extraDomainNames = [ "*.${domain}" ];
          dnsProvider = "cloudflare";
          dnsResolver = "1.1.1.1:53";
          dnsAuthoritativePropagationCheck = true;
          dnsRecursivePropagationCheck = true;
          group = config.services.caddy.group;
          environmentFile =
            if domain == cfg.baseDomain then cfg.cloudflareApiTokenFile
            else (
              let extra = cfg.extraAcmeDomains.${domain};
              in if extra.cloudflareApiTokenFile != null
                then extra.cloudflareApiTokenFile
                else cfg.cloudflareApiTokenFile
            );
          reloadServices = [ "caddy.service" ];
        };
      }) acmeDomains);
    };

    # Plain Caddy (no plugins needed) with ACME-managed certs
    services.caddy = {
      enable = true;
      globalConfig = ''
        auto_https off
        ${lib.optionalString cfg.metrics.enable ''
        metrics {
          per_host
        }
        ''}
        ${lib.optionalString (cfg.trustedProxies != [ ]) ''
        servers {
          trusted_proxies static ${lib.concatStringsSep " " cfg.trustedProxies}
          client_ip_headers CF-Connecting-IP
        }
        ''}
      '';
      # HTTP to HTTPS redirects for every ACME apex + wildcard.
      virtualHosts = lib.listToAttrs (
        lib.concatMap (domain: [
          {
            name = "http://${domain}";
            value.extraConfig = ''
              redir https://{host}{uri}
            '';
          }
          {
            name = "http://*.${domain}";
            value.extraConfig = ''
              redir https://{host}{uri}
            '';
          }
        ]) acmeDomains
      ) // lib.optionalAttrs cfg.metrics.enable {
        # remote_ip checks the connecting address, not CF-Connecting-IP.
        "http://:${toString cfg.metrics.port}" = {
          extraConfig = lib.optionalString (cfg.metrics.firewallInterface == null) "bind 127.0.0.1\n" + ''
            @denied not remote_ip ${lib.concatStringsSep " " cfg.metrics.allowFrom}
            respond @denied 403
            metrics /metrics
          '';
        };
      } // lib.mapAttrs (name: hostCfg: {
        inherit (hostCfg) serverAliases;
        useACMEHost = if hostCfg.useACMEHost != null then hostCfg.useACMEHost else cfg.baseDomain;
        logFormat = lib.mkIf cfg.logAccess ''
          output file ${config.services.caddy.logDir}/${name}.log {
            roll_size 100mb
            roll_keep 5
            roll_keep_for 720h
          }
          format json
        '';
        extraConfig = ''
          ${lib.optionalString (hostCfg.basicAuth != null) ''
          basic_auth {
            ${lib.concatStringsSep "\n    " (lib.mapAttrsToList (user: hash: "${user} ${hash}") hostCfg.basicAuth)}
          }
          ''}
          ${lib.optionalString (hostCfg.proxyPass != null) "reverse_proxy ${hostCfg.proxyPass}"}
          ${hostCfg.extraConfig}
        '';
      }) cfg.virtualHosts;
    };

    # Open HTTP and HTTPS ports
    networking.firewall.allowedTCPPorts = lib.mkIf (cfg.firewallInterfaces == null) [ 80 443 ];
    networking.firewall.interfaces = lib.mkMerge [
      (lib.mkIf (cfg.firewallInterfaces != null)
        (lib.genAttrs cfg.firewallInterfaces (_: { allowedTCPPorts = [ 80 443 ]; })))
      (lib.mkIf (cfg.metrics.enable && cfg.metrics.firewallInterface != null) {
        ${cfg.metrics.firewallInterface}.allowedTCPPorts = [ cfg.metrics.port ];
      })
    ];
  });
}
