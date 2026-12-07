# Transmission BitTorrent client service
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.podman-services.transmission;
in {
  options.services.podman-services.transmission = {
    enable = mkEnableOption "Transmission BitTorrent client";
    passwordFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "Path to Transmission RPC password file";
    };
    configDir = mkOption {
      type = types.str;
      default = "/mnt/docker/transmission/config";
      description = "Transmission config directory";
    };
    downloadsDir = mkOption {
      type = types.str;
      default = "/mnt/media";
      description = "Transmission downloads directory";
    };
    useVpnNamespace = mkOption {
      type = types.bool;
      default = false;
      description = "Run Transmission in WireGuard VPN network namespace";
    };
    vpnNamespace = mkOption {
      type = types.str;
      default = "wg_client";
      description = "Network namespace name for VPN";
    };
  };

  config = mkIf cfg.enable {
    # Create environment file for Transmission with password from secret
    # If using VPN namespace, ensure it exists before starting Transmission
    systemd.services.podman-transmission = mkMerge [
      (mkIf (cfg.passwordFile != null) {
        preStart = ''
          umask 077
          cat > /tmp/transmission.env <<EOF
PASS=$(cat ${cfg.passwordFile})
EOF
        '';
      })
      (mkIf cfg.useVpnNamespace {
        requires = [ "${cfg.vpnNamespace}.service" ];
        after = [ "${cfg.vpnNamespace}.service" ];
      })
    ];

    virtualisation.oci-containers.containers.transmission = {
      image = "linuxserver/transmission:latest";
      autoStart = true;
      # Ports configuration: if using VPN namespace, bind to localhost only
      # since we'll use a proxy socket to access from outside the namespace
      ports = if cfg.useVpnNamespace then [
        "127.0.0.1:9091:9091"
        "0.0.0.0:51413:51413/tcp"
        "0.0.0.0:51413:51413/udp"
      ] else [
        "0.0.0.0:9091:9091"
        "0.0.0.0:51413:51413/tcp"
        "0.0.0.0:51413:51413/udp"
      ];
      volumes = [
        "${cfg.configDir}:/config"
        "${cfg.downloadsDir}:/downloads"
        "${cfg.downloadsDir}:/watch"
      ];
      environment = {
        PUID = "1000";
        PGID = "100";
        TZ = "Europe/Madrid";
        USER = "admin";
        # TRANSMISSION_WEB_HOME removido - usar UI por defecto
        # Si quieres usar una UI personalizada como Combustion o Transmission Web Control:
        # 1. Descarga la UI en /mnt/docker/transmission/config/web-ui/
        # 2. Descomenta y configura: TRANSMISSION_WEB_HOME = "/config/web-ui/combustion/";
      };
      environmentFiles = mkIf (cfg.passwordFile != null) [ "/tmp/transmission.env" ];
      extraOptions = [ "--pull=newer" ] ++ (
        if cfg.useVpnNamespace then [
          "--network=ns:/var/run/netns/${cfg.vpnNamespace}"
        ] else []
      );
    };

    # Proxy socket for WebUI access when using VPN namespace
    # This allows accessing Transmission WebUI from outside the namespace
    systemd.sockets.transmission-proxy = mkIf cfg.useVpnNamespace {
      enable = true;
      description = "Proxy socket for Transmission WebUI";
      listenStreams = [ "0.0.0.0:9091" ];
      wantedBy = [ "sockets.target" ];
    };

    systemd.services.transmission-proxy = mkIf cfg.useVpnNamespace {
      enable = true;
      description = "Proxy to Transmission WebUI in VPN namespace";
      requires = [
        "podman-transmission.service"
        "transmission-proxy.socket"
      ];
      after = [
        "podman-transmission.service"
        "transmission-proxy.socket"
      ];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=5min 127.0.0.1:9091";
        PrivateNetwork = "no";
      };
    };
  };
}
