{ config, network, inputs, ... }:

{
  age.secrets.grafana_secret_key = {
    file = "${inputs.secrets}/grafana_secret_key.age";
    owner = "grafana";
  };

  services.grafana.settings.security.secret_key = "$__file{${config.age.secrets.grafana_secret_key.path}}";

  # Monitoring services
  services.podman-services.monitoring = {
    grafana = {
      enable = true;
      port = 3000;
      listenAddress = "127.0.0.1";  # Caddy serves it as *.local.dbr.io
      enableGrizzly = true; # Install grizzly tool for managing dashboards as code
    };

    prometheus = {
      enable = true;
      port = 9090;
      listenAddress = "127.0.0.1";  # Caddy serves it as *.local.dbr.io
      enableNodeExporter = true;
      enableSmartctlExporter = false;  # Disabled: would wake disks constantly
      enableZfsExporter = false;       # Disabled: would wake disks constantly
      enableCadvisor = false;          # Disabled: no containers running
      enableTasmotaExporter = true;
      enableWireguardExporter = true;  # handshake age + RX/TX over wg0 to hoth
      # Caddy per-host traffic: hoth (public sites) over WireGuard, scarif local.
      scrapeTargets = [{
        job_name = "caddy";
        static_configs = [
          { targets = [ "${network.wireguard.hoth}:9180" ]; labels.instance = "hoth"; }
          { targets = [ "127.0.0.1:${toString config.services.caddy-proxy.metrics.port}" ]; labels.instance = "scarif"; }
        ];
      } {
        # caleon reads the thermostat once a minute; faster scrapes only repeat values.
        job_name = "caleon";
        static_configs = [{
          targets = [ "127.0.0.1:${toString config.services.podman-services.caleon.port}" ];
        }];
      }];
      enableBlackboxExporter = true;
      blackboxTargets = [
        "https://photos.dbr.io/"
        "https://vw.local.dbr.io/api/config"
        "https://sb.dbr.io/"
        "https://status.dbr.io/"
      ];
      # Disk sleep monitoring (hdparm -C doesn't wake disks)
      diskSleepMonitor = {
        enable = true;
        disks = [ "/dev/sda" "/dev/sdb" "/dev/sdc" "/dev/sdd" "/dev/sde" "/dev/sdf" ];
        interval = "1min";
      };
      # Service CPU/Memory monitoring (lightweight, via cgroups)
      # Runs every 2min via timer - much lighter than process-exporter
      serviceCpuMonitor = {
        enable = true;
        interval = "2min";
        services = [
          # Core services
          "immich.service"
          "immich-machine-learning.service"
          # Databases
          "postgresql.service"
          # Monitoring
          "grafana.service"
          "prometheus.service"
          "prometheus-node-exporter.service"
          # Other
          "homepage-dashboard.service"
          "caddy.service"
        ];
      };
    };
  };

  services.caddy-proxy.virtualHosts = {
    # Grafana - Metrics & Dashboards
    "grafana.local.dbr.io" = {
      proxyPass = "http://127.0.0.1:${toString config.services.podman-services.monitoring.grafana.port}";
    };

    # Prometheus - Metrics Collection
    "prometheus.local.dbr.io" = {
      proxyPass = "http://127.0.0.1:${toString config.services.podman-services.monitoring.prometheus.port}";
    };
  };
}
