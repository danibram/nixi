{ config, lib, ... }:

{
  services.podman-services.konae = {
    enable = true;
    # Apps and path addresses on konae.app; the editor and owner MCP stay on konae.es.
    domain = "konae.app";
    publicOrigin = "https://app.konae.es";
    image = "ghcr.io/danibram/konae:0.18.2@sha256:25a5e8bcacd3ae8604f083286e0c859e42ecbfbd22d74db7cf553380ee538a48";
    environmentFile = config.age.secrets.konae_env.path;
    # kamynando2 carries 249 MB of files from the old app, the largest 11 MB.
    fileMaxBytes = 12 * 1024 * 1024;
    filesQuotaBytes = 512 * 1024 * 1024;
    # Hash of the encrypted file, not its path: the path names the whole flake
    # source and would restart Konae on every unrelated commit.
    restartTriggers = [ (builtins.hashFile "sha256" config.age.secrets.konae_env.file) ];
  };

  virtualisation.oci-containers.containers.konae.environment.KONAE_STORAGE_LEASE_SECONDS = "60";

  virtualisation.oci-containers.containers.konae.environmentFiles =
    lib.mkAfter [ config.age.secrets.konae_storage.path ];
}
