# Podman services configuration for scarif (rootful)
{ config, network, inputs, ... }:

{
  # Enable Podman (rootful)
  services.podman = {
    enable = true;
    dockerCompat = true;  # Enable Docker CLI compatibility
  };

  # Enable Podman services
  services.podman-services = {
    # Immich configuration
    immich = {
      enable = true;
      port = network.immichPort;
      mediaLocation = "/mnt/docker/immich";
      group = "users";
    };

    vaultwarden = {
      enable = true;
      domain = "https://vw.local.dbr.io";
    };

    # Transmission configuration
    transmission = {
      enable = false;
      passwordFile = config.age.secrets.transmission_rpc_password.path;
      configDir = "/mnt/docker/transmission/config";
      downloadsDir = "/mnt/media";
      useVpnNamespace = true;
      vpnNamespace = "wg_client";
    };

    # Copyparty configuration
    copyparty = {
      enable = true;
      gatewayPort = network.copypartyGatewayPort;
      wireguardAddress = network.wireguard.scarif;
      trustedPeer = network.wireguard.hoth;
      accountAccess = "admin";
      configDir = "/mnt/docker/copyparty/config";
      mediaDir = "/mnt/media";
      privateDomain = "files.local.dbr.io";
      publicDomain = "files.dbr.io";
    };

    # SOREL °CALEON thermostat: web UI at caleon.local.dbr.io, metrics to Prometheus
    caleon = {
      enable = true;
      telegramAlerts = true;
      image = "localhost/caleon:0.1.7-local.7975354a01";
      thermostatHost = "10.0.0.103";
    };
  };

  systemd.services.podman-vaultwarden.unitConfig.ConditionFileNotEmpty =
    "${config.services.podman-services.vaultwarden.dataDir}/db.sqlite3";

  # Secrets for Podman services
  age.secrets.immich_db_password = {
    file = "${inputs.secrets}/immich_db_password.age";
    mode = "0400";
  };

  age.secrets.transmission_rpc_password = {
    file = "${inputs.secrets}/transmission_rpc_password.age";
    mode = "0400";
  };
}
