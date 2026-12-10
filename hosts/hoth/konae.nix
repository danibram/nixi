{ config, lib, pkgs, ... }:

{
  services.podman-services.konae = {
    enable = true;
    # Apps and path addresses on konae.app; the editor and owner MCP stay on konae.es.
    domain = "konae.app";
    publicOrigin = "https://app.konae.es";
    image = "ghcr.io/danibram/konae:0.18.1@sha256:601fd94591acc21a7645dd7038e1509e9b57212cc1b3784fd59918f0795f44b5";
    environmentFile = config.age.secrets.konae_env.path;
    # kamynando2 carries 249 MB of files from the old app, the largest 11 MB.
    fileMaxBytes = 12 * 1024 * 1024;
    filesQuotaBytes = 512 * 1024 * 1024;
    # Hash of the encrypted file, not its path: the path names the whole flake
    # source and would restart Konae on every unrelated commit.
    restartTriggers = [ (builtins.hashFile "sha256" config.age.secrets.konae_env.file) ];
  };

  # The S3 writer lease can outlive Konae by 15 seconds after a stop.
  systemd.services.podman-konae.preStart = lib.mkBefore ''
    ${pkgs.coreutils}/bin/sleep 16
  '';

  virtualisation.oci-containers.containers.konae.environmentFiles =
    lib.mkAfter [ config.age.secrets.konae_storage.path ];
}
