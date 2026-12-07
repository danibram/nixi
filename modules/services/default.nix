# Podman services - imports all service modules
{ inputs, ... }:

{
  imports = [
    ../caddy.nix
    ./caleon
    ./immich
    ./immich-public-proxy
    ./konae
    ./paperless
    ./scrapy-bot
    ./transmission
    ./copyparty
    ./homepage
    ./vaultwarden
    ./whoami
    ./monitoring/grafana
    ./monitoring/prometheus
  ];
}
