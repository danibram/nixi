{ config, lib, pkgs, ... }:

let
  cfg = config.services.podman-services.konae;
  cache = pkgs.writeShellScript "konae-019-cache" ''
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.jq pkgs.curl ]}
    ${builtins.readFile ./konae-019-cache.sh}
  '';
  reconcile = phase: ''
    ${pkgs.util-linux}/bin/setpriv --reuid=10001 --regid=10001 --clear-groups \
      ${cache} ${phase} ${lib.escapeShellArg cfg.dataDir} ${toString cfg.port}
  '';
in
{
  services.podman-services.konae = {
    enable = true;
    # Apps and path addresses on konae.app; the editor and owner MCP stay on konae.es.
    domain = "konae.app";
    publicOrigin = "https://app.konae.es";
    image = "ghcr.io/danibram/konae:0.33.0@sha256:456e12e6dd4a61814280da24e1e37a5f47cdc2c5b36a5c4452166530b2068cd3";
    socketActivation = true;
    editorDir = "/var/lib/konae-editor";
    environmentFile = config.age.secrets.konae_env.path;
    # kamynando2 carries 249 MB of files from the old app, the largest 11 MB.
    fileMaxBytes = 12 * 1024 * 1024;
    filesQuotaBytes = 512 * 1024 * 1024;
    # Hash of the encrypted file, not its path: the path names the whole flake
    # source and would restart Konae on every unrelated commit.
    restartTriggers = [
      (builtins.hashFile "sha256" config.age.secrets.konae_env.file)
      (builtins.hashFile "sha256" config.age.secrets.konae_storage.file)
    ];
  };

  virtualisation.oci-containers.containers.konae.extraOptions = lib.mkAfter [ "--stop-timeout=60" ];

  virtualisation.oci-containers.containers.konae.environment = {
    KONAE_STORAGE_LEASE_SECONDS = "60";
    # Pages keep loading through an S3 stall shorter than this; saves still wait for S3.
    KONAE_STORAGE_REVALIDATE_SECONDS = "30";
    # Reopening the clinic after a minute of inactivity exceeds the proxy timeout.
    KONAE_APP_IDLE_SECONDS = "0";
    MALLOC_ARENA_MAX = "2";
    MALLOC_TRIM_THRESHOLD_ = "131072";
  };

  systemd.services.podman-konae = lib.mkIf (lib.hasPrefix "ghcr.io/danibram/konae:0.19.0@" cfg.image) {
    preStart = lib.mkAfter (reconcile "before");
    postStart = ''
      if ${pkgs.curl}/bin/curl -fsS --noproxy '*' --retry 90 --retry-delay 1 --retry-connrefused \
        --max-time 3 -o /dev/null http://127.0.0.1:${toString cfg.port}/_konae/health; then
        ${reconcile "after"}
      fi
    '';
  };

  virtualisation.oci-containers.containers.konae.environmentFiles =
    lib.mkAfter [ config.age.secrets.konae_storage.path ];
}
