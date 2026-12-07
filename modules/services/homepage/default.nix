{
  config,
  lib,
  ...
}:
let
  service = "homepage-dashboard";
  cfg = config.services.podman-services.homepage;
in
{
  options.services.podman-services.homepage = {
    enable = lib.mkEnableOption "Homepage Dashboard";

    port = lib.mkOption {
      type = lib.types.int;
      default = 8080;
      description = "Port for Homepage Dashboard";
    };

    baseDomain = lib.mkOption {
      type = lib.types.str;
      default = "localhost";
      description = "Base domain for the homepage";
    };

    allowedHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Additional allowed hosts for Homepage (e.g., IP addresses, alternative domains)";
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Environment file for secrets (API keys, passwords, etc.)";
    };

    monitoredServices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ service ];
    };

    misc = lib.mkOption {
      default = [ ];
      type = lib.types.listOf (
        lib.types.attrsOf (
          lib.types.submodule {
            options = {
              description = lib.mkOption {
                type = lib.types.str;
              };
              href = lib.mkOption {
                type = lib.types.str;
              };
              siteMonitor = lib.mkOption {
                type = lib.types.str;
              };
              icon = lib.mkOption {
                type = lib.types.str;
              };
            };
          }
        )
      );
    };

    services = lib.mkOption {
      default = { };
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              description = "Service display name";
            };
            description = lib.mkOption {
              type = lib.types.str;
              description = "Service description";
            };
            url = lib.mkOption {
              type = lib.types.str;
              description = "Service URL";
            };
            icon = lib.mkOption {
              type = lib.types.str;
              description = "Service icon";
            };
            category = lib.mkOption {
              type = lib.types.str;
              description = "Service category (Media, Downloads, Services, etc.)";
            };
            container = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Container name for Docker/Podman widget (shows CPU/RAM stats)";
            };
            widget = lib.mkOption {
              type = lib.types.nullOr lib.types.attrs;
              default = null;
              description = "Custom widget configuration for service-specific stats";
            };
          };
        }
      );
      description = "Services to display on the homepage";
    };
  };

  config = lib.mkIf cfg.enable {
    services.glances.enable = true;

    # Grant homepage access to Podman socket and configure environment file
    systemd.services.homepage-dashboard = {
      serviceConfig = lib.mkMerge [
        {
          SupplementaryGroups = [ "podman" ];
        }
        (lib.mkIf (cfg.environmentFile != null) {
          EnvironmentFile = [ cfg.environmentFile ];
        })
      ];
    };

    services.${service} = {
      enable = true;
      listenPort = cfg.port;
      environmentFile =
        let
          # Homepage validates the *exact* Host header (often includes the port),
          # so we allow both "host" and "host:port" forms.
          ensurePortSuffix = host:
            if builtins.match ".*:[0-9]+$" host != null then
              host
            else
              "${host}:${toString cfg.port}";

          hosts =
            lib.lists.unique (
              [
                cfg.baseDomain
                (ensurePortSuffix cfg.baseDomain)
              ]
              ++ cfg.allowedHosts
              ++ (map ensurePortSuffix cfg.allowedHosts)
            );

          allHosts = lib.concatStringsSep "," hosts;
        in
        builtins.toFile "homepage-base.env" ''
          HOMEPAGE_ALLOWED_HOSTS=${allHosts}
          HOMEPAGE_VAR_TITLE=Scarif Dashboard
          HOMEPAGE_VAR_SEARCH_PROVIDER=google
          LOG_LEVEL=info
        '';

      customCSS = ''
        body, html {
          font-family: SF Pro Display, Helvetica, Arial, sans-serif !important;
        }
        .font-medium {
          font-weight: 700 !important;
        }
        .font-light {
          font-weight: 500 !important;
        }
        .font-thin {
          font-weight: 400 !important;
        }
        #information-widgets {
          padding-left: 1.5rem;
          padding-right: 1.5rem;
        }
        div#footer {
          display: none;
        }
        .services-group.basis-full.flex-1.px-1.-my-1 {
          padding-bottom: 3rem;
        };
      '';

      settings = {
        layout = [
          {
            Glances = {
              header = false;
              style = "row";
              columns = 4;
            };
          }
          {
            Media = {
              header = true;
              style = "column";
            };
          }
          {
            Downloads = {
              header = true;
              style = "column";
            };
          }
          {
            Services = {
              header = true;
              style = "column";
            };
          }
          {
            Monitoring = {
              header = true;
              style = "column";
            };
          }
        ];
        headerStyle = "clean";
        statusStyle = "dot";
        hideVersion = "true";
      };

      # Configure Docker/Podman integration for container stats
      docker = {
        podman = {
          socket = "/run/podman/podman.sock";
        };
      };

      services =
        let
          homepageCategories = [
            "Media"
            "Downloads"
            "Services"
            "Monitoring"
          ];

          # Group services by category
          servicesByCategory = category:
            lib.attrsets.filterAttrs (
              _name: value: value.category == category
            ) cfg.services;

          # Convert service config to homepage format
          serviceToHomepage = name: svc: {
            "${svc.name}" = lib.mkMerge [
              {
                icon = svc.icon;
                description = svc.description;
                href = "http://${svc.url}";
                siteMonitor = "http://${svc.url}";
              }
              # Add container widget if container name is specified
              (lib.mkIf (svc.container != null) {
                widget = {
                  type = "docker";
                  server = "podman";
                  container = svc.container;
                };
              })
              # Add custom widget if specified
              (lib.mkIf (svc.widget != null && svc.container == null) {
                widget = svc.widget;
              })
            ];
          };
        in
        lib.lists.forEach homepageCategories (cat: {
          "${cat}" = lib.lists.forEach
            (lib.attrsets.mapAttrsToList (name: value: { inherit name value; }) (servicesByCategory cat))
            (x: serviceToHomepage x.name x.value);
        })
        ++ [ { Misc = cfg.misc; } ]
        ++ [
          {
            Glances =
              let
                port = toString config.services.glances.port;
              in
              [
                {
                  Info = {
                    widget = {
                      type = "glances";
                      url = "http://localhost:${port}";
                      metric = "info";
                      chart = false;
                      version = 4;
                    };
                  };
                }
                {
                  "CPU Temp" = {
                    widget = {
                      type = "glances";
                      url = "http://localhost:${port}";
                      metric = "sensor:Package id 0";
                      chart = false;
                      version = 4;
                    };
                  };
                }
                {
                  Processes = {
                    widget = {
                      type = "glances";
                      url = "http://localhost:${port}";
                      metric = "process";
                      chart = false;
                      version = 4;
                    };
                  };
                }
                {
                  Network = {
                    widget = {
                      type = "glances";
                      url = "http://localhost:${port}";
                      metric = "network:enp7s0";
                      chart = false;
                      version = 4;
                    };
                  };
                }
              ];
          }
        ];
    };

    # If you're using Caddy, uncomment this section:
    # services.caddy.virtualHosts."${cfg.baseDomain}" = {
    #   useACMEHost = cfg.baseDomain;
    #   extraConfig = ''
    #     reverse_proxy http://127.0.0.1:${toString cfg.port}
    #   '';
    # };
  };
}
