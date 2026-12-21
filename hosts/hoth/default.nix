{ config, lib, pkgs, ... }:

{

  imports = [
    ../../modules/services/konae/monitor.nix
    ./agenix-decrypt.nix
    ./web-ingress.nix
    ./disk.nix  # Disko disk configuration
    ./users.nix
    ./caddy.nix
    ./immich-public-proxy.nix
    ./storage.nix
    ./konae.nix
    ./konae-drill.nix
    ./secrets.nix
    ./vpn.nix
    ../../modules/common/nix.nix
    ../../modules/common/ssh.nix
    ../../modules/common/locale.nix
    ../../modules/common/users.nix
    ../../modules/common/telegram-notify.nix
    ../../modules/common/fail2ban.nix
    ../../modules/common/firewall-cloud.nix
    ../../modules/common/podman.nix
    ../../modules/services/copyparty/public-proxy.nix
    ../../modules/services/immich-public-proxy
    ../../modules/services/konae
    ../../modules/services/scrapy-bot
  ];

  networking = {
    hostName = "hoth";
    useDHCP = lib.mkDefault true;
  };

  # Filesystem is managed by disko (see disk.nix)

  # Use zram for swap (compressed RAM swap, good for cloud VMs)
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # SSH listens on port 69 over Tailscale and over WireGuard. wg0 has a single
  # peer, scarif, so `just ssh hoth-wg` jumps through scarif when Tailscale is
  # down. If both fail, use the Hetzner web console (see terraform/README.md).
  services.openssh.ports = lib.mkForce [ 69 ];
  services.openssh.openFirewall = false;
  networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = config.services.openssh.ports;
  networking.firewall.interfaces.${config.services.wireguard-server.interface}.allowedTCPPorts = config.services.openssh.ports;
  services.openssh.settings.KbdInteractiveAuthentication = false;

  services.fail2ban.jails.sshd.settings.port = "69";

  # Hetzner Cloud VM (KVM/QEMU) — needs virtio_* drivers in the initrd to
  # see the disk and NIC. Without these, stage 1 can't find the root
  # partition by label and the boot hangs.
  boot.initrd.availableKernelModules = [
    "ata_piix" "uhci_hcd" "sd_mod" "sr_mod"
    "virtio_pci" "virtio_mmio" "virtio_blk" "virtio_scsi" "virtio_net"
  ];
  boot.initrd.kernelModules = [ "virtio_balloon" "virtio_console" "virtio_rng" ];

  # Bootloader: BIOS/legacy mode for Hetzner Cloud VMs
  boot.loader = {
    systemd-boot.enable = false;
    grub = {
      enable = true;
      efiSupport = false;  # Hetzner Cloud uses BIOS, not EFI
      # disko handles device configuration
    };
  };

  environment.systemPackages = with pkgs; [
    git
  ];

  # System-level zsh — required for users whose login shell is pkgs.zsh.
  programs.zsh.enable = true;

  # Passwordless sudo for the wheel group. The auth gate is the SSH key
  # (services.openssh: PasswordAuthentication = false, PermitRootLogin = no);
  # a sudo password added nothing — only made remote maintenance painful.
  security.sudo.wheelNeedsPassword = false;

  # Home-manager: per-user declarative dotfiles (zsh + starship + plugins).
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { username = "luke"; };
    users.luke = import ../../users/luke;
  };

  # Podman + services
  services.podman.enable = true;

  services.copyparty-public-proxy = {
    enable = true;
    domain = "files.dbr.io";
    upstream = "http://10.200.200.2:3924";
  };

  services.podman-services.scrapy-bot = {
    enable = true;
    port = 4000;
    image = "rg.fr-par.scw.cloud/ddbr/dbr-scrapy-bot:v45";
    environmentFile = config.age.secrets.scrapy_bot_env.path;
  };

  system.stateVersion = "25.11";
}
