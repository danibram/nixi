# Tailscale VPN for secure remote access
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.tailscale-vpn;
in {
  options.services.tailscale-vpn = {
    enable = mkEnableOption "Tailscale VPN";
    authKeyFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "Path to file containing Tailscale auth key for automatic authentication";
    };
    exitNode = mkOption {
      type = types.bool;
      default = false;
      description = "Allow this machine to be used as an exit node";
    };
    advertiseRoutes = mkOption {
      type = types.listOf types.str;
      default = [];
      description = "Routes to advertise to other Tailscale nodes (e.g., local LAN)";
      example = [ "192.168.1.0/24" "10.0.0.0/24" ];
    };
  };

  config = mkIf cfg.enable {
    # Enable Tailscale service
    services.tailscale = {
      enable = true;
      openFirewall = true;  # Allow Tailscale traffic through firewall
      useRoutingFeatures = if cfg.exitNode || cfg.advertiseRoutes != [] then "server" else "client";
    };

    # Auto-authenticate if auth key is provided
    systemd.services.tailscale-autoconnect = mkIf (cfg.authKeyFile != null) {
      description = "Automatic connection to Tailscale";
      after = [ "network-pre.target" "tailscale.service" ];
      wants = [ "network-pre.target" "tailscale.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        # Wait for tailscaled to be ready
        sleep 2

        # Check if already authenticated
        status="$(${pkgs.tailscale}/bin/tailscale status -json | ${pkgs.jq}/bin/jq -r .BackendState)"
        if [ "$status" = "Running" ]; then
          echo "Tailscale already connected"
          exit 0
        fi

        # Authenticate with auth key
        AUTH_KEY=$(cat ${cfg.authKeyFile})
        if ! ${pkgs.tailscale}/bin/tailscale up --auth-key "$AUTH_KEY" \
          ${optionalString cfg.exitNode "--advertise-exit-node"} \
          ${optionalString (cfg.advertiseRoutes != []) "--advertise-routes=${concatStringsSep "," cfg.advertiseRoutes}"}; then
          echo "WARNING: tailscale up failed (auth key may be invalid/expired); leaving service successful so activation can continue."
          exit 0
        fi
      '';
    };

    # Ensure IP forwarding is enabled if advertising routes or acting as exit node
    boot.kernel.sysctl = mkIf (cfg.exitNode || cfg.advertiseRoutes != []) {
      "net.ipv4.ip_forward" = 1;
      "net.ipv6.conf.all.forwarding" = 1;
    };

    # Add tailscale CLI to system packages
    environment.systemPackages = [ pkgs.tailscale ];
  };
}
