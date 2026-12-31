# Prometheus monitoring system
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.podman-services.monitoring.prometheus;
  # Grafana connects to localhost regardless of where Prometheus listens
  prometheusUrl = "http://localhost:${toString cfg.port}";

  # Script that collects CPU/Memory usage per systemd service from cgroups
  # Runs periodically via timer - no constant polling like process-exporter
  serviceCpuScript = pkgs.writeShellScript "service-cpu-metrics" ''
    #!/bin/bash
    PATH="${pkgs.coreutils}/bin:${pkgs.gnugrep}/bin:${pkgs.gawk}/bin:${pkgs.systemd}/bin:$PATH"

    OUTPUT_FILE="/var/lib/prometheus-node-exporter/service_resources.prom"
    TEMP_FILE=$(mktemp)

    echo "# HELP service_cpu_seconds_total Total CPU time consumed by service (from cgroups)" >> "$TEMP_FILE"
    echo "# TYPE service_cpu_seconds_total counter" >> "$TEMP_FILE"
    echo "# HELP service_memory_bytes Current memory usage of service (from cgroups)" >> "$TEMP_FILE"
    echo "# TYPE service_memory_bytes gauge" >> "$TEMP_FILE"

    # Services to monitor - add your services here
    SERVICES="${concatStringsSep " " cfg.serviceCpuMonitor.services}"

    for svc in $SERVICES; do
      # Get CPU usage in nanoseconds from systemctl (reads cgroups)
      cpu_ns=$(systemctl show "$svc" --property=CPUUsageNSec --value 2>/dev/null || echo "0")
      if [ -n "$cpu_ns" ] && [ "$cpu_ns" != "" ]; then
        # Convert nanoseconds to seconds
        cpu_sec=$(awk "BEGIN {printf \"%.6f\", $cpu_ns / 1000000000}")
        echo "service_cpu_seconds_total{service=\"$svc\"} $cpu_sec" >> "$TEMP_FILE"
      fi

      # Get memory usage from systemctl (reads cgroups)
      mem_bytes=$(systemctl show "$svc" --property=MemoryCurrent --value 2>/dev/null || echo "0")
      if [ -n "$mem_bytes" ] && [ "$mem_bytes" != "" ] && [ "$mem_bytes" != "[not set]" ]; then
        echo "service_memory_bytes{service=\"$svc\"} $mem_bytes" >> "$TEMP_FILE"
      fi
    done

    mv "$TEMP_FILE" "$OUTPUT_FILE"
    chmod 644 "$OUTPUT_FILE"
  '';

  # Script that checks disk power state and outputs Prometheus metrics
  # Uses hdparm -C which doesn't wake the disk
  diskSleepScript = pkgs.writeShellScript "disk-sleep-metrics" ''
    #!/bin/bash
    PATH="${pkgs.coreutils}/bin:${pkgs.gnugrep}/bin:${pkgs.gawk}/bin:$PATH"

    OUTPUT_FILE="/var/lib/prometheus-node-exporter/disk_sleep.prom"
    TEMP_FILE=$(mktemp)

    echo "# HELP disk_sleeping Disk sleep state (1=sleeping/standby, 0=active/spinning)" > "$TEMP_FILE"
    echo "# TYPE disk_sleeping gauge" >> "$TEMP_FILE"

    for disk in ${concatStringsSep " " cfg.diskSleepMonitor.disks}; do
      if [ -b "$disk" ]; then
        state=$(${pkgs.hdparm}/bin/hdparm -C "$disk" 2>/dev/null | grep -i "state" | awk '{print $NF}')
        diskname=$(basename "$disk")

        case "$state" in
          standby|sleeping)
            echo "disk_sleeping{device=\"$diskname\"} 1" >> "$TEMP_FILE"
            ;;
          active|idle|active/idle)
            echo "disk_sleeping{device=\"$diskname\"} 0" >> "$TEMP_FILE"
            ;;
          *)
            echo "disk_sleeping{device=\"$diskname\"} 0" >> "$TEMP_FILE"
            ;;
        esac
      fi
    done

    mv "$TEMP_FILE" "$OUTPUT_FILE"
    chmod 644 "$OUTPUT_FILE"
  '';
in {
  options.services.podman-services.monitoring.prometheus = {
    enable = mkEnableOption "Prometheus monitoring system";
    port = mkOption {
      type = types.int;
      default = 9090;
      description = "Port for Prometheus service";
    };
    listenAddress = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "Address to listen on";
    };
    scrapeTargets = mkOption {
      type = types.listOf types.attrs;
      default = [];
      description = "List of scrape targets for Prometheus";
    };
    enableNodeExporter = mkOption {
      type = types.bool;
      default = true;
      description = "Enable node_exporter for system metrics";
    };
    enableSmartctlExporter = mkOption {
      type = types.bool;
      default = true;
      description = "Enable smartctl_exporter for disk SMART metrics";
    };
    enableZfsExporter = mkOption {
      type = types.bool;
      default = true;
      description = "Enable ZFS metrics collection";
    };
    enableCadvisor = mkOption {
      type = types.bool;
      default = false;
      description = "Enable cAdvisor for container metrics (CPU, RAM, network per container)";
    };

    enableTasmotaExporter = mkOption {
      type = types.bool;
      default = false;
      description = "Enable tasmota-exporter for Tasmota metrics";
    };

    enableWireguardExporter = mkOption {
      type = types.bool;
      default = false;
      description = "Enable wireguard-exporter (handshake age + RX/TX per peer).";
    };

    enableBlackboxExporter = mkOption {
      type = types.bool;
      default = false;
      description = "Enable blackbox_exporter (HTTPS probes for external services).";
    };

    blackboxTargets = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "https://photos.dbr.io/" "https://vw.dbr.io/vault/" ];
      description = "List of URLs probed by blackbox_exporter every 60s.";
    };

    diskSleepMonitor = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Enable disk sleep state monitoring (uses hdparm -C, doesn't wake disks)";
      };
      disks = mkOption {
        type = types.listOf types.str;
        default = [];
        example = [ "/dev/sda" "/dev/sdb" "/dev/sdc" "/dev/sdd" ];
        description = "List of disk devices to monitor for sleep state";
      };
      interval = mkOption {
        type = types.str;
        default = "1min";
        description = "How often to check disk state (systemd timer format)";
      };
    };

    serviceCpuMonitor = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Enable per-service CPU/memory monitoring via cgroups (lightweight alternative to process-exporter)";
      };
      services = mkOption {
        type = types.listOf types.str;
        default = [];
        example = [ "immich-server.service" "grafana.service" "postgresql.service" ];
        description = "List of systemd service names to monitor";
      };
      interval = mkOption {
        type = types.str;
        default = "2min";
        description = "How often to collect service metrics (systemd timer format)";
      };
    };
  };

  config = mkIf cfg.enable {
    services.grafana = {
      provision = {
        enable = true;
        # Grafana provisioning files require apiVersion=1 at the root.
        datasources.settings = {
          apiVersion = 1;
          datasources = [
            {
              name = "Prometheus";
              uid = "DS_PROMETHEUS";
              type = "prometheus";
              url = prometheusUrl;
              isDefault = true;
              editable = false;
            }
          ];
        };
      };
    };

    services.prometheus = {
      enable = true;
      listenAddress = cfg.listenAddress;
      port = cfg.port;
      globalConfig.scrape_interval = "60s";  # Reduced frequency for better C-states
      scrapeConfigs = cfg.scrapeTargets ++ [
        (mkIf cfg.enableNodeExporter {
          job_name = "node";
          # 30s so textfile-collector outputs (openfan, disk-sleep, service-cpu)
          # surface in dashboards close to real time. node-exporter is local and
          # only enables cheap collectors (no systemd), so the extra scrapes
          # don't compromise C-states.
          scrape_interval = "30s";
          static_configs = [{
            targets = [ "localhost:${toString config.services.prometheus.exporters.node.port}" ];
          }];
        })
      ] ++ (optional cfg.enableSmartctlExporter {
        job_name = "smartctl";
        scrape_interval = "5m";  # SMART data doesn't change often
        static_configs = [{
          targets = [ "localhost:${toString config.services.prometheus.exporters.smartctl.port}" ];
        }];
      }) ++ (optional cfg.enableZfsExporter {
        job_name = "zfs";
        scrape_interval = "2m";  # ZFS stats don't need frequent updates
        static_configs = [{
          targets = [ "localhost:${toString config.services.prometheus.exporters.zfs.port}" ];
        }];
      }) ++ (optional cfg.enableCadvisor {
        job_name = "cadvisor";
        static_configs = [{
          targets = [ "localhost:8090" ];  # cAdvisor default port
        }];
        scrape_interval = "60s";
      }) ++ (optional cfg.enableTasmotaExporter {
        job_name = "tasmota";
        static_configs = [{
          targets = [ "localhost:8888" ];
        }];
        scrape_interval = "60s";
      }) ++ (optional cfg.enableWireguardExporter {
        job_name = "wireguard";
        static_configs = [{
          targets = [ "localhost:${toString config.services.prometheus.exporters.wireguard.port}" ];
        }];
        scrape_interval = "30s";
      }) ++ (optional cfg.enableBlackboxExporter {
        job_name = "blackbox-http";
        metrics_path = "/probe";
        params.module = [ "http_2xx" ];
        static_configs = [{ targets = cfg.blackboxTargets; }];
        relabel_configs = [
          { source_labels = [ "__address__" ]; target_label = "__param_target"; }
          { source_labels = [ "__param_target" ]; target_label = "instance"; }
          { target_label = "__address__"; replacement = "localhost:${toString config.services.prometheus.exporters.blackbox.port}"; }
        ];
        scrape_interval = "60s";
      });

      exporters = {
        node = mkIf cfg.enableNodeExporter {
          enable = true;
          listenAddress = "127.0.0.1";
          enabledCollectors = [
            # NOTE: "systemd" collector removed - causes constant D-Bus polling
            # preventing CPU from entering C-states. Use textfile collector instead
            # for service status if needed.
            "cpu"
            "hwmon"
            "loadavg"
            "meminfo"
            "time"
            "uname"
            # netclass: reads /sys/class/net/<dev>/operstate — used to monitor
            # tailscale0/wg0 up state. No continuous polling.
            "netclass"
          ] ++ (optional (cfg.diskSleepMonitor.enable || cfg.serviceCpuMonitor.enable) "textfile");
          # Enable textfile collector for disk sleep and service CPU metrics
          extraFlags = mkIf (cfg.diskSleepMonitor.enable || cfg.serviceCpuMonitor.enable) [
            "--collector.textfile.directory=/var/lib/prometheus-node-exporter"
          ];

          disabledCollectors = [
            "diskstats"
            "filesystem"
            "netdev"
            "netstat"
            "pressure"
            "entropy"
            "vmstat"   # Causes frequent /proc reads
            "stat"     # Causes frequent /proc reads
            "systemd"  # D-Bus polling prevents C-states
          ];
        };

        smartctl = mkIf cfg.enableSmartctlExporter {
          enable = true;
          # When disabled, smartd provides critical alerts instead
        };

        zfs = mkIf cfg.enableZfsExporter {
          enable = true;
        };

        wireguard = mkIf cfg.enableWireguardExporter {
          enable = true;
          listenAddress = "127.0.0.1";
          # Map peer pubkeys to human-readable names in metrics labels.
          # File at /etc/wireguard/peers.conf; format: "<pubkey>=<name>".
          withRemoteIp = true;
        };

        blackbox = mkIf cfg.enableBlackboxExporter {
          enable = true;
          listenAddress = "127.0.0.1";
          configFile = pkgs.writeText "blackbox.yml" (builtins.toJSON {
            modules = {
              http_2xx = {
                prober = "http";
                timeout = "10s";
                http = {
                  preferred_ip_protocol = "ip4";
                  valid_status_codes = [ ];  # any 2xx
                  fail_if_ssl = false;
                  fail_if_not_ssl = true;
                };
              };
            };
          });
        };
      };
    };

    # Textfile collector directory for custom metrics
    systemd.tmpfiles.rules = mkIf (cfg.diskSleepMonitor.enable || cfg.serviceCpuMonitor.enable) [
      "d /var/lib/prometheus-node-exporter 0755 root root -"
    ];

    # Disk sleep state monitoring
    systemd.services.disk-sleep-monitor = mkIf cfg.diskSleepMonitor.enable {
      description = "Check disk sleep state for Prometheus";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = diskSleepScript;
      };
    };

    systemd.timers.disk-sleep-monitor = mkIf cfg.diskSleepMonitor.enable {
      description = "Timer for disk sleep state monitoring";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitActiveSec = cfg.diskSleepMonitor.interval;
      };
    };

    # Service CPU/Memory monitoring (lightweight cgroups-based)
    systemd.services.service-cpu-monitor = mkIf cfg.serviceCpuMonitor.enable {
      description = "Collect per-service CPU/memory metrics from cgroups";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = serviceCpuScript;
      };
    };

    systemd.timers.service-cpu-monitor = mkIf cfg.serviceCpuMonitor.enable {
      description = "Timer for service CPU/memory monitoring";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = cfg.serviceCpuMonitor.interval;
      };
    };

    # cAdvisor for monitoring Podman containers
    virtualisation.oci-containers.containers.cadvisor = mkIf cfg.enableCadvisor {
      image = "gcr.io/cadvisor/cadvisor:latest";
      autoStart = true;
      ports = [ "127.0.0.1:8090:8080" ];  # Localhost only for security
      volumes = [
        "/:/rootfs:ro"
        "/var/run:/var/run:ro"
        "/sys:/sys:ro"
        "/var/lib/containers:/var/lib/containers:ro"
        "/dev/disk:/dev/disk:ro"
        # Docker-compatible socket (created by dockerSocket.enable)
        "/var/run/docker.sock:/var/run/docker.sock:ro"
      ];
      cmd = [
        "--docker=unix:///var/run/docker.sock"
        "--housekeeping_interval=30s"
        "--max_housekeeping_interval=35s"
        "--event_storage_event_limit=default=0"
        "--event_storage_age_limit=default=0"
        "--disable_metrics=percpu,sched,tcp,udp,disk,diskIO,hugetlb,referenced_memory,cpu_topology,resctrl"
        "--store_container_labels=false"
      ];
      extraOptions = [
        "--pull=newer"
        "--privileged"  # Required to access system metrics
      ];
    };
  };
}
