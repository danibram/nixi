# USB Automount configuration
{ config, ... }:

{
  services.usb-automount = {
    enable = true;
    mountPoint = "/mnt";
    user = "root";
    group = "wheel";
    # notifyCommand = "notify";  # Descomentar para notificaciones Telegram
  };
}
