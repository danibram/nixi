{ config, inputs, ... }:

let
  cfg = config.services.podman-services.konae;
  editorZone = "local.konae.es";
  editorHost = "app.${editorZone}";
  env = config.age.secrets.konae_scarif_env;
  konae = import ../../modules/services/konae/proxy.nix {
    inherit cfg;
    access = [ "10.0.0.0/24" "100.64.0.0/10" "fd7a:115c:a1e0::/48" ];
  };
in
{
  age.secrets.konae_scarif_env = {
    file = "${inputs.secrets}/konae_scarif_env.age";
    mode = "0400";
  };

  services.podman-services.konae = {
    enable = true;
    domain = "local.konae.app";
    publicOrigin = "https://${editorHost}";
    image = "ghcr.io/danibram/konae:0.34.2@sha256:5d07493fd0e92151893f85ba390589d79ae72ff70350fffe547da41847ccfe81";
    socketActivation = true;
    environmentFile = env.path;
    restartTriggers = [ (builtins.hashFile "sha256" env.file) ];
  };

  services.caddy-proxy = {
    # The ACME challenge CNAME delegates DNS validation to dbr.io.
    extraAcmeDomains."${cfg.domain}" = { };
    extraAcmeDomains."${editorZone}" = { };
    virtualHosts = {
      "${editorHost}" = konae.site editorZone;
      "${cfg.domain}" = konae.site cfg.domain;
      "*.${cfg.domain}" = konae.site cfg.domain;
    };
  };
}
