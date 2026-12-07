## Certificate Flow with `security.acme` + Caddy

Here's how the new approach works:

### 1. Certificate Acquisition (via `security.acme`)

```nix
security.acme.certs.${cfg.baseDomain} = {
  domain = cfg.baseDomain;                    # e.g., "dbr.io"
  extraDomainNames = [ "*.${cfg.baseDomain}" ]; # wildcard: "*.dbr.io"
  dnsProvider = "cloudflare";
  environmentFile = cfg.cloudflareApiTokenFile; # CF_DNS_API_TOKEN=...
  group = config.services.caddy.group;        # Caddy can read the certs
  reloadServices = [ "caddy.service" ];       # Reload Caddy on renewal
};
```

**What happens:**

1. NixOS runs **lego** (an ACME client) via a systemd service
2. Lego requests a wildcard certificate from Let's Encrypt for `dbr.io` + `*.dbr.io`
3. Let's Encrypt sends a **DNS-01 challenge** (requires proving domain ownership via DNS)
4. Lego uses the Cloudflare API (`CF_DNS_API_TOKEN`) to create a `_acme-challenge.dbr.io` TXT record
5. Let's Encrypt verifies the DNS record and issues the certificate
6. Certificates are stored in `/var/lib/acme/dbr.io/` with proper permissions

### 2. Certificate Usage (via Caddy)

```nix
services.caddy.virtualHosts."status.dbr.io" = {
  useACMEHost = "dbr.io";  # ← Use the ACME-managed cert
  extraConfig = ''
    reverse_proxy http://127.0.0.1:8080
  '';
};
```

**What happens:**

1. Caddy reads the pre-existing certificates from `/var/lib/acme/dbr.io/`
2. The `group = config.services.caddy.group` ensures Caddy has read permissions
3. Caddy serves HTTPS using those certs (it doesn't manage them itself)
4. When certs renew, `reloadServices = [ "caddy.service" ]` triggers Caddy to reload

### 3. The Flow Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                     Certificate Acquisition                      │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  security.acme (lego)                                           │
│       │                                                          │
│       ├──► Request cert from Let's Encrypt                      │
│       │         │                                                │
│       │         ▼                                                │
│       │    DNS-01 Challenge                                      │
│       │         │                                                │
│       │         ▼                                                │
│       ├──► Cloudflare API (create TXT record)                   │
│       │         │                                                │
│       │         ▼                                                │
│       │    Let's Encrypt verifies                               │
│       │         │                                                │
│       │         ▼                                                │
│       └──► Certs saved to /var/lib/acme/dbr.io/                 │
│                 │                                                │
│                 ▼                                                │
│            reloadServices → systemctl reload caddy               │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│                     Certificate Usage                            │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  Caddy (plain, no plugins)                                      │
│       │                                                          │
│       ├──► useACMEHost = "dbr.io"                               │
│       │         │                                                │
│       │         ▼                                                │
│       └──► Reads certs from /var/lib/acme/dbr.io/               │
│                 │                                                │
│                 ├── fullchain.pem                                │
│                 ├── key.pem                                      │
│                 └── ...                                          │
│                                                                  │
│       Serves HTTPS for:                                          │
│         - status.dbr.io                                          │
│         - sb.dbr.io                                              │
│         - (any *.dbr.io)                                         │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

### Why This Is Better


| Old Approach (Caddy + Cloudflare plugin) | New Approach (security.acme + plain Caddy) |
| ---------------------------------------- | ------------------------------------------ |
| Requires custom Caddy build with plugin  | Uses stock `pkgs.caddy`                    |
| Each vhost gets its own cert             | Single wildcard cert for all subdomains    |
| Caddy manages ACME internally            | NixOS manages ACME centrally               |
| Build can fail (Go module issues)        | No custom builds needed                    |
