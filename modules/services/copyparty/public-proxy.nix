{ config, lib, ... }:
let
  cfg = config.services.copyparty-public-proxy;
in {
  options.services.copyparty-public-proxy = {
    enable = lib.mkEnableOption "Public copyparty share links through WireGuard";
    domain = lib.mkOption {
      type = lib.types.str;
      default = "files.dbr.io";
      description = "Public hostname for shared links";
    };
    upstream = lib.mkOption {
      type = lib.types.str;
      default = "http://10.200.200.2:3924";
      description = "Scarif's restricted HTTP gateway on WireGuard";
    };
  };

  config = lib.mkIf cfg.enable {
    services.caddy-proxy.virtualHosts.${cfg.domain}.extraConfig = ''
      log_skip
      ${import ./share-routes.nix {
        inherit (cfg) upstream;
        upstreamHost = "{upstream_hostport}";
      }}
    '';
  };
}
