# Grafana monitoring dashboard
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.podman-services.monitoring.grafana;
in {
  options.services.podman-services.monitoring.grafana = {
    enable = mkEnableOption "Grafana monitoring dashboard";
    port = mkOption {
      type = types.int;
      default = 3000;
      description = "Port for Grafana service";
    };
    listenAddress = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "Address to listen on";
    };
    enableGrizzly = mkOption {
      type = types.bool;
      default = false;
      description = "Install grizzly tool for managing Grafana resources as code";
    };
  };

  config = mkIf cfg.enable {
    services.grafana = {
      enable = true;
      provision = {
        enable = true;
        # Grafana provisioning files require apiVersion=1 at the root.
        dashboards.settings = {
          apiVersion = 1;
          providers = [
            {
              name = "NAS Dashboards";
              type = "file";
              # Check for dashboard file changes rarely (dashboards are deployed via NixOS)
              updateIntervalSeconds = 3600;  # 1 hour - reduces disk/CPU activity
              disableDeletion = true;
              options = {
                path = "/etc/grafana-dashboards";
                foldersFromFilesStructure = true;
              };
            }
          ];
        };
      };
      settings = {
        server = {
          http_addr = cfg.listenAddress;
          http_port = cfg.port;
        };
        # Disable telemetry and update checks
        analytics.reporting_enabled = false;
        analytics.check_for_updates = false;
        analytics.feedback_links_enabled = false;

        live.enabled = false;

        dashboards.min_refresh_interval = "1m";

        feature_toggles.enable = "";
        snapshots.external_enabled = false;
        alerting.enabled = false;
        unified_alerting.enabled = false;
      };
    };

    # Copy ALL dashboards from the dashboards/ directory
    # Any JSON file you add to ./dashboards/ will be automatically provisioned
    environment.etc."grafana-dashboards" = {
      source = ./dashboards;
      # This copies the entire directory, so adding new dashboards is easy:
      # Just create a new .json file in modules/podman/services/monitoring/grafana/dashboards/
    };

    # Install grizzly if enabled (tool for managing Grafana resources as code)
    environment.systemPackages = mkIf cfg.enableGrizzly [
      pkgs.grizzly
    ];
  };
}
