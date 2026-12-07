{ config, ... }:

{
  # Immich Public Proxy — fronts photos.dbr.io and talks to Immich on scarif
  # over the WireGuard overlay (10.200.200.2 = scarif host-side wg peer).
  services.podman-services.immich-public-proxy = {
    enable = true;
    image = "ghcr.io/danibram/immich-proxy-go:1.23.0@sha256:b158f0a71a1e8573c15eeec8754dacca7fd24920258eedbd10fd22d80b1aab21";
    port = 3000;
    cookieSecretFile = config.age.secrets.immich_proxy_cookie_secret.path;
    settings = {
      immich.url = "http://10.200.200.2:2283";
      proxy = {
        port = 3000;
        public_url = "https://photos.dbr.io";
      };
      options = {
        allow_download = true;
        show_metadata = true;
        max_download_quality = "original";
        # Zoom upgrades to full resolution (still gated per-share by Immich's
        # allowDownload flag).
        max_zoom_quality = "fullsize";
        # Edge-cache public-share thumbnails on Cloudflare (needs the CF Cache
        # Rule from the immich-proxy-go README to take effect); protected
        # shares only cache in the visitor's own browser.
        share_media_cache_ttl = 86400;
        # private, browser-only cache — a week is low-risk and smooths flaky
        # mobile connections (tiles remount on scroll in the virtual gallery).
        protected_media_cache_ttl = 604800;
      };
      security = {
        rate_limit = 1000;
        password_rate_limit = 5;
        max_upload_size = 100;
        # Chunked uploads (v1.17.0): the web client splits a file over the
        # single-shot cap into <100 MB chunks (Cloudflare's edge body limit),
        # the proxy spools them and forwards one file to Immich. Worst-case
        # spool = max_upload_sessions * max_chunked_upload_size, kept at 5 GB on
        # this 38 GB VPS. The client uploads one large file at a time, so 2
        # sessions is enough and favours a larger per-file cap.
        chunked_upload_enabled = true;
        upload_chunk_size = 50;          # MB, must stay under Cloudflare's 100 MB
        max_chunked_upload_size = 2560;  # MB (2.5 GB) per file
        max_upload_sessions = 2;         # 2 * 2.5 GB = 5 GB worst-case spool
        allowed_origins = [ "https://photos.dbr.io" ];
        enable_hsts = false;        # Cloudflare/Caddy handle HSTS
        hotlink_protection = true;  # block direct API access from off-domain
        # Behind Caddy (which rewrites X-Forwarded-For from CF-Connecting-IP):
        # without this every visitor shares ONE rate-limit bucket — including
        # the 5/min password brute-force limiter, which was effectively global.
        trust_proxy_headers = true;
        # TLS terminates at Caddy/Cloudflare; the proxy itself speaks HTTP, so
        # auth cookies need the Secure flag forced.
        force_secure_cookies = true;
      };
      analytics.posthog.enabled = false;
    };
  };
}
