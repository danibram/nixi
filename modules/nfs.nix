# NFS Server - macOS optimized with security options
{ config, lib, ... }:

with lib;

let
  cfg = config.services.nfs-server;

  # Build export options string
  securityOpts =
    if cfg.allSquash then
      "all_squash,anonuid=${toString cfg.anonUid},anongid=${toString cfg.anonGid}"
    else if cfg.rootSquash then
      "root_squash"
    else
      "no_root_squash";

  exportOpts = concatStringsSep "," [
    "rw"
    (if cfg.async then "async" else "sync")
    "insecure"
    "no_subtree_check"
    securityOpts
    "crossmnt"
    "fsid=0"
  ];
in {
  options.services.nfs-server = {
    enable = mkEnableOption "NFS server with macOS compatibility";

    exportPath = mkOption {
      type = types.str;
      example = "/srv/nfs";
      description = "Path to export via NFS";
    };

    firewallInterfaces = mkOption {
      type = types.listOf types.str;
      example = [ "enp7s0" ];
      description = "Interfaces on which the firewall opens the NFS, rpcbind, statd, lockd and mountd ports.";
    };

    allowedNetwork = mkOption {
      type = types.str;
      example = "192.0.2.0/24";
      description = "Network CIDR allowed to access the NFS share";
    };

    async = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Use async mode to reduce disk wake-ups.
        Safe with ZFS since it has its own transaction model.
        Set to false for stricter consistency on non-ZFS filesystems.
      '';
    };

    # ═══════════════════════════════════════════════════════════════════════════
    # SECURITY OPTIONS
    # ═══════════════════════════════════════════════════════════════════════════

    allSquash = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Map ALL client users to anonUid/anonGid (recommended for home NAS).
        This means any client acts as the specified user, preventing
        UID mismatch issues and providing consistent permissions.
      '';
    };

    rootSquash = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Map root (UID 0) on clients to nobody (safer default).
        Ignored if allSquash is enabled.
      '';
    };

    anonUid = mkOption {
      type = types.int;
      default = 1000;
      description = "UID to map anonymous/squashed users to (typically your main user)";
    };

    anonGid = mkOption {
      type = types.int;
      default = 100;
      description = "GID to map anonymous/squashed users to (typically 'users' group = 100)";
    };
  };

  config = mkIf cfg.enable {
    # ═══════════════════════════════════════════════════════════════════════════
    # NFS SERVER
    # ═══════════════════════════════════════════════════════════════════════════
    # NFSv4 is preferred for macOS (simpler, single port 2049)
    #
    # Security model:
    # - allSquash (default): ALL clients map to anonUid:anonGid
    #   This is the safest for home NAS - no UID mismatch issues
    # - rootSquash: Only root is mapped to nobody
    # - no_root_squash: Dangerous, root on client = root on server
    #
    # Note: For enterprise security, consider Kerberos (krb5p)
    # but that requires a KDC and is complex for home use.

    services.nfs.server = {
      enable = true;

      # Use fixed ports for firewall predictability
      lockdPort = 4001;
      mountdPort = 4002;
      statdPort = 4000;

      exports = ''
        ${cfg.exportPath}  ${cfg.allowedNetwork}(${exportOpts})
      '';
    };

    # Open the NFS ports only where clients are.
    networking.firewall.interfaces = genAttrs cfg.firewallInterfaces (_: rec {
      # nfs, statd, lockd, mountd, rpcbind
      allowedTCPPorts = [ 2049 4000 4001 4002 111 ];
      allowedUDPPorts = allowedTCPPorts;
    });
  };
}
