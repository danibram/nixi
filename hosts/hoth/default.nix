{ config, lib, pkgs, inputs, ... }:

{

  imports = [
    ./agenix-decrypt.nix
    ./web-ingress.nix
    ./disk.nix  # Disko disk configuration
    ./users.nix
    ../../modules/common/nix.nix
    ../../modules/common/ssh.nix
    ../../modules/common/locale.nix
    ../../modules/common/users.nix
    ../../modules/common/telegram-notify.nix
    ../../modules/common/fail2ban.nix
    ../../modules/common/tailscale.nix
    ../../modules/common/firewall-cloud.nix
    ../../modules/common/podman.nix
    ../../modules/services/copyparty/public-proxy.nix
    ../../modules/services/immich-public-proxy
    ../../modules/services/konae
    ../../modules/services/scrapy-bot
  ];

  networking = {
    hostName = "hoth";
    useDHCP = lib.mkDefault true;
  };

  # Filesystem is managed by disko (see disk.nix)

  # Use zram for swap (compressed RAM swap, good for cloud VMs)
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # SSH on port 69 (keep 22 enabled too to avoid lockouts
  # during early provisioning / nixos-infect transitions).
  services.openssh.ports = lib.mkForce [ 69 ];
  services.openssh.openFirewall = false;
  networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = config.services.openssh.ports;
  services.openssh.settings.KbdInteractiveAuthentication = false;

  # Fail2ban: protect SSH on both 22 and 69
  services.fail2ban.jails.sshd.settings.port = "69";

  # Hetzner Cloud VM (KVM/QEMU) — needs virtio_* drivers in the initrd to
  # see the disk and NIC. Without these, stage 1 can't find the root
  # partition by label and the boot hangs.
  boot.initrd.availableKernelModules = [
    "ata_piix" "uhci_hcd" "sd_mod" "sr_mod"
    "virtio_pci" "virtio_mmio" "virtio_blk" "virtio_scsi" "virtio_net"
  ];
  boot.initrd.kernelModules = [ "virtio_balloon" "virtio_console" "virtio_rng" ];

  # Bootloader: BIOS/legacy mode for Hetzner Cloud VMs
  boot.loader = {
    systemd-boot.enable = false;
    grub = {
      enable = true;
      efiSupport = false;  # Hetzner Cloud uses BIOS, not EFI
      # disko handles device configuration
    };
  };

  environment.systemPackages = with pkgs; [
    git
  ];

  # System-level zsh — required for users whose login shell is pkgs.zsh.
  programs.zsh.enable = true;

  # Passwordless sudo for the wheel group. The auth gate is the SSH key
  # (services.openssh: PasswordAuthentication = false, PermitRootLogin = no);
  # a sudo password added nothing — only made remote maintenance painful.
  security.sudo.wheelNeedsPassword = false;

  # Home-manager: per-user declarative dotfiles (zsh + starship + plugins).
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { username = "luke"; };
    users.luke = import ../../users/luke;
  };

  # Podman + services
  services.podman.enable = true;

  services.copyparty-public-proxy = {
    enable = true;
    domain = "files.dbr.io";
    upstream = "http://10.200.200.2:3924";
  };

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

    # Real client IP from CF-Connecting-IP (required for fail2ban to ban
    # the actual offender, not Cloudflare). Update from
    # https://www.cloudflare.com/ips/ when CF changes ranges (rare).
    trustedProxies = [
      "173.245.48.0/20" "103.21.244.0/22" "103.22.200.0/22" "103.31.4.0/22"
      "141.101.64.0/18" "108.162.192.0/18" "190.93.240.0/20" "188.114.96.0/20"
      "197.234.240.0/22" "198.41.128.0/17" "162.158.0.0/15" "104.16.0.0/13"
      "104.24.0.0/14" "172.64.0.0/13" "131.0.72.0/22"
      "2400:cb00::/32" "2606:4700::/32" "2803:f800::/32" "2405:b500::/32"
      "2405:8100::/32" "2a06:98c0::/29" "2c0f:f248::/32"
    ];

    # JSON access logs per vhost (consumed by fail2ban below).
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
        proxyPass = "http://127.0.0.1:3000";
        extraConfig = ''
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

  services.podman-services.konae = {
    enable = true;
    # Apps and path addresses on konae.app; the editor and owner MCP stay on konae.es.
    domain = "konae.app";
    publicOrigin = "https://app.konae.es";
    image = "ghcr.io/danibram/konae:0.17.1@sha256:b933bc900a8088f25c43676d3fbf46ff9fcc4a96faeafb768aa76ae90a95dc0e";
    environmentFile = config.age.secrets.konae_env.path;
    # kamynando2 carries 249 MB of files from the old app, the largest 11 MB.
    fileMaxBytes = 12 * 1024 * 1024;
    filesQuotaBytes = 512 * 1024 * 1024;
    # Hash of the encrypted file, not its path: the path names the whole flake
    # source and would restart Konae on every unrelated commit.
    restartTriggers = [ (builtins.hashFile "sha256" config.age.secrets.konae_env.file) ];
  };

  # The S3 writer lease can outlive Konae by 15 seconds after a stop.
  systemd.services.podman-konae.preStart = lib.mkBefore ''
    ${pkgs.coreutils}/bin/sleep 16
  '';

  services.podman-services.scrapy-bot = {
    enable = true;
    port = 4000;
    image = "rg.fr-par.scw.cloud/ddbr/dbr-scrapy-bot:v45";
    environmentFile = config.age.secrets.scrapy_bot_env.path;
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

  services.tailscale-vpn = {
    enable = true;
    authKeyFile = config.age.secrets.tailscale_auth_key.path;
  };

  age.secrets.tailscale_auth_key = {
    file = "${inputs.secrets}/tailscale_auth_key.age";
    mode = "0400";
  };

  age.secrets.cloudflare_api_token = {
    file = "${inputs.secrets}/cloudflare_api_token.age";
    mode = "0400";
  };

  age.secrets.konae_cloudflare_api_token = {
    file = "${inputs.secrets}/konae_cloudflare_api_token.age";
    mode = "0400";
  };

  age.secrets.scrapy_bot_env = {
    file = "${inputs.secrets}/scrapy_bot_env.age";
    mode = "0400";
  };

  age.secrets.immich_proxy_cookie_secret = {
    file = "${inputs.secrets}/immich_proxy_cookie_secret.age";
    mode = "0400";
  };

  virtualisation.oci-containers.containers.konae.environmentFiles =
    lib.mkAfter [ config.age.secrets.konae_storage.path ];

  age.secrets.konae_storage = {
    file = "${inputs.secrets}/konae_storage.age";
    mode = "0400";
  };

  age.secrets.konae_env = {
    file = "${inputs.secrets}/konae_env.age";
    mode = "0400";
  };

  services.wireguard-server = {
    enable = true;
    port = 51820;
    privateKeyFile = config.age.secrets.wireguard_server_private_key.path;
    address = "10.200.200.1/24";
    peers = [
      # scarif host-side wg0 (mgmt overlay: hoth ↔ scarif point-to-point).
      # Used by immich-public-proxy → Immich on 10.200.200.2:2283.
      {
        publicKey = "YmiKIk1BiaAYeInky6A/OVsJy6KBX+0DTwD+bw7yeyY=";
        allowedIPs = [ "10.200.200.2/32" ];
      }
      # Future second peer for Transmission egress (scarif netns wg_client).
      # Generate a NEW keypair when re-enabling Transmission, then uncomment:
      # {
      #   publicKey = "<scarif-netns-pubkey>";
      #   allowedIPs = [ "10.200.200.3/32" ];
      # }
    ];
  };

  age.secrets.wireguard_server_private_key = {
    file = "${inputs.secrets}/wireguard_server_private_key.age";
    mode = "0400";
  };

  # ─── fail2ban filters + jails for Caddy-fronted services ─────────────
  # These read Caddy's JSON access logs (services.caddy-proxy.logAccess = true).
  # client_ip in the JSON is the real visitor (thanks to trustedProxies above).

  environment.etc."fail2ban/filter.d/caddy-scan.conf".text = ''
    [Definition]
    # Obvious vulnerability scanners hitting paths that should never be probed
    # on a NixOS host. One hit = ban (bantime escalates on repeat offenders).
    failregex = "client_ip":"<HOST>"[^}]*"uri":"[^"]*\.env[^"]*"
                "client_ip":"<HOST>"[^}]*"uri":"[^"]*(wp-admin|wp-login|xmlrpc\.php|phpmyadmin|adminer)[^"]*"
                "client_ip":"<HOST>"[^}]*"uri":"[^"]*\.git/[^"]*"
                "client_ip":"<HOST>"[^}]*"uri":"[^"]*/\.aws/[^"]*"
                "client_ip":"<HOST>"[^}]*"uri":"[^"]*\.\.(%%2f|/)[^"]*"
    ignoreregex =
  '';

  services.fail2ban.jails = {
    caddy-scan.settings = {
      enabled = true;
      filter = "caddy-scan";
      backend = "auto";
      logpath = "/var/log/caddy/*.log";
      maxretry = 1;       # one obvious scan attempt = ban
      findtime = "5m";
      bantime = "24h";
    };
  };

  system.stateVersion = "25.11";
}
