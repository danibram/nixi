# Disko configuration for Hetzner Cloud VM
# Used by nixos-anywhere for declarative disk partitioning
{ ... }:

{
  disko.devices = {
    disk = {
      main = {
        type = "disk";
        device = "/dev/sda";
        content = {
          type = "gpt";
          partitions = {
            # BIOS boot partition (for GRUB on BIOS systems)
            boot = {
              size = "1M";
              type = "EF02";  # BIOS boot partition
            };
            # Root partition.
            # Disko auto-derives the partition label as `disk-<diskname>-<partname>`
            # (here: `disk-main-root`). Do NOT set `name` explicitly — disko
            # prepends `disk-main-` to it again, producing `disk-main-disk-main-root`
            # which the initrd then can't find.
            root = {
              size = "100%";
              content = {
                type = "filesystem";
                format = "ext4";
                mountpoint = "/";
              };
            };
          };
        };
      };
    };
  };
}
