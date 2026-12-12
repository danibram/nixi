{ config, lib, ... }:

{
  # Caddy reverse proxy with Cloudflare DNS challenge
  services.caddy-proxy = {
    enable = true;
    email = "info@dbr.io";
    baseDomain = "dbr.io";
    # Separate wildcard cert: konae.es + *.konae.es (*.dbr.io does not cover it).
    # Token is from the Cloudflare account that owns konae.es, not dbr.io.
    extraAcmeDomains = {
      "konae.es" = {
        cloudflareApiTokenFile = config.age.secrets.konae_cloudflare_api_token.path;
      };
      "konae.app" = {
        cloudflareApiTokenFile = config.age.secrets.konae_cloudflare_api_token.path;
      };
    };
    cloudflareApiTokenFile = config.age.secrets.cloudflare_api_token.path;

    # Log the visitor's address from CF-Connecting-IP instead of Cloudflare's.
    # Update from https://www.cloudflare.com/ips/ when Cloudflare changes ranges.
    trustedProxies = [
      "173.245.48.0/20" "103.21.244.0/22" "103.22.200.0/22" "103.31.4.0/22"
      "141.101.64.0/18" "108.162.192.0/18" "190.93.240.0/20" "188.114.96.0/20"
      "197.234.240.0/22" "198.41.128.0/17" "162.158.0.0/15" "104.16.0.0/13"
      "104.24.0.0/14" "172.64.0.0/13" "131.0.72.0/22"
      "2400:cb00::/32" "2606:4700::/32" "2803:f800::/32" "2405:b500::/32"
      "2405:8100::/32" "2a06:98c0::/29" "2c0f:f248::/32"
    ];

    # JSON access logs per vhost.
    logAccess = true;

    # Per-host traffic metrics, read by Prometheus on scarif over WireGuard.
    metrics = {
      enable = true;
      allowFrom = [ "10.200.200.2/32" ];
      firewallInterface = "wg0";
    };

    virtualHosts = {
      "status.dbr.io" = {
        extraConfig = ''
          respond "ଘ(੭*ˊᵕˋ)੭* ̀ˋ uppiness check" 200
        '';
      };

      "photos.dbr.io" = {
        extraConfig = ''
          reverse_proxy http://127.0.0.1:3000 {
            header_up X-Forwarded-For {client_ip}
            header_up X-Real-IP {client_ip}
          }
          handle_errors {
            respond "" {http.error.status_code}
          }
        '';
      };

      # Scrapy Slack bot
      "sb.dbr.io" = {
        proxyPass = "http://127.0.0.1:4000";
      };

      # Konae — MCP/owner origin. No editor SPA yet; whole host → Kernel.
      "app.konae.es" = {
        useACMEHost = "konae.es";
        extraConfig = ''
          request_body {
            max_size 26MB
          }
          reverse_proxy 127.0.0.1:8787
        '';
      };

      # The Konae site (home, docs, llms.txt), an app with konae.es as its custom domain.
      "konae.es" = {
        useACMEHost = "konae.es";
        proxyPass = "http://127.0.0.1:8787";
      };

      # Path addresses (/p/<name>) live on konae.app; everything else goes to konae.es.
      "konae.app" = {
        useACMEHost = "konae.app";
        extraConfig = ''
          handle /p/* {
            reverse_proxy 127.0.0.1:8787
          }
          handle {
            redir https://konae.es{uri} permanent
          }
        '';
      };

      # Names apps held before konae.app; the Kernel redirects them to konae.app.
      "*.konae.es" = {
        useACMEHost = "konae.es";
        proxyPass = "http://127.0.0.1:8787";
      };

      # Published apps: <slug>.konae.app (or <slug>-xxxxxx when taken).
      "*.konae.app" = {
        useACMEHost = "konae.app";
        proxyPass = "http://127.0.0.1:8787";
      };
    };
  };

  services.caddy.virtualHosts."photos.dbr.io".logFormat = lib.mkForce ''
    output file ${config.services.caddy.logDir}/photos.dbr.io.log {
      roll_size 100mb
      roll_keep 5
      roll_keep_for 720h
    }
    format filter {
      wrap json
      fields {
        request>uri delete
        request>headers delete
        resp_headers delete
      }
    }
  '';
}
