{ config, pkgs, lib, inputs, ... }:

# Power Management for NAS
# Configures disk spindown, NFS optimizations, and ZFS tuning for energy efficiency
#
# Key strategies:
# 1. hd-idle: Spins down HDDs after inactivity (better than hdparm for NAS)
# 2. ZFS tuning: Reduces sync frequency to avoid constant disk wake
# 3. NFS tuning: Prevents unnecessary disk access
# 4. Avoid noisy cron jobs that wake disks

let
  # Spindown time in seconds (10 minutes = 600 seconds)
  # Adjust based on your usage pattern:
  # - 5 min (300s): Aggressive, more spin cycles
  # - 10 min (600s): Balanced
  # - 20 min (1200s): Conservative, fewer spin cycles but more energy use
  spindownSeconds = 600;

  # Identify your HDDs vs SSDs
  # SSDs should NOT have spindown configured (they don't spin)
  # List your HDD device names here (without /dev/)
  hddDevices = [
    "sda"  # Adjust to your actual HDD devices
    "sdb"  # ZFS pool disks
    "sdc"
    "sdd"
    "sde"
  ];

in
{

  # ═══════════════════════════════════════════════════════════════════════════
  # HD-IDLE: Spin down HDDs after inactivity
  # ═══════════════════════════════════════════════════════════════════════════
  # hd-idle is preferred over hdparm for NAS because:
  # - It monitors actual I/O activity (not just ATA commands)
  # - Works better with ZFS and software RAID
  # - More reliable spindown detection

  environment.systemPackages = with pkgs; [
    hd-idle
    ethtool  # For network interrupt coalescing
    powertop

  ];

  systemd.services.hd-idle = {
    description = "HDD spin-down daemon";
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.hd-idle}/bin/hd-idle -i ${toString spindownSeconds}";
      Restart = "always";
    };
  };

  # ═══════════════════════════════════════════════════════════════════════════
  # DEBUGGING TIPS
  # ═══════════════════════════════════════════════════════════════════════════
  # Check disk state:      hdparm -C /dev/sdX
  # Monitor disk activity: iostat -x 1
  # Find what wakes disks: iotop -aoP
  # Check hd-idle status:  journalctl -u hd-idle
  # Power consumption:     powertop

  # ═══════════════════════════════════════════════════════════════════════════
  # NETWORK INTERRUPT COALESCING
  # ═══════════════════════════════════════════════════════════════════════════
  # Batch network interrupts to reduce CPU wakeups
  # Higher values = fewer wakeups but more latency
  # 125 µs is a good balance for NAS workloads

  systemd.services.network-coalesce-force = {
    description = "Force network interrupt coalescing after initialization";
    after = [ "network-online.target" "dhcpcd.service" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      # Give 5 seconds extra margin after boot for network to stabilize
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 5";
      ExecStart = "${pkgs.ethtool}/bin/ethtool -C enp7s0 rx-usecs 125";
      RemainAfterExit = true;
    };
  };
}
