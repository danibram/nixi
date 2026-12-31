{ config, inputs, network, ... }:

{
  # Caddy reverse proxy with HTTPS for local services
  # Tailscale clients can reach the same local domains as LAN clients.
  services.caddy-proxy = {
    enable = true;
    email = "info@dbr.io";
    baseDomain = "local.dbr.io";
    firewallInterfaces = [ network.scarif.lanInterface "tailscale0" ];
    cloudflareApiTokenFile = config.age.secrets.cloudflare_api_token.path;

    # Per-host traffic metrics for the local Prometheus (loopback only).
    metrics.enable = true;

    virtualHosts = {
      # Immich - Photo & Video Management
      "photos.local.dbr.io" = {
        proxyPass = "http://127.0.0.1:${toString config.services.immich.port}";
      };

      "vw.local.dbr.io" = {
        extraConfig = ''
          @private remote_ip 10.0.0.0/24 100.64.0.0/10 fd7a:115c:a1e0::/48
          handle @private {
            reverse_proxy http://127.0.0.1:${toString config.services.podman-services.vaultwarden.port}
          }
          handle {
            respond 403
          }
        '';
      };

      # caleon - SOREL °CALEON thermostat (no auth: Tailscale/LAN only)
      "caleon.local.dbr.io" = {
        extraConfig = ''
          @private remote_ip 10.0.0.0/24 100.64.0.0/10 fd7a:115c:a1e0::/48
          handle @private {
            reverse_proxy http://127.0.0.1:${toString config.services.podman-services.caleon.port}
          }
          handle {
            respond 403
          }
        '';
      };
    };
  };

  age.secrets.cloudflare_api_token = {
    file = "${inputs.secrets}/cloudflare_api_token.age";
    mode = "0400";
  };
}
