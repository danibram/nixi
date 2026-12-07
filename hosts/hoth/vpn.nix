{ config, network, ... }:

{
  # tailscaled-autoconnect logs in with the key only when the node needs it,
  # and fails loudly if the key is rejected.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    useRoutingFeatures = "client";
    authKeyFile = config.age.secrets.tailscale_auth_key.path;
  };

  services.wireguard-server = {
    enable = true;
    externalInterface = network.hoth.publicInterface;
    port = 51820;
    privateKeyFile = config.age.secrets.wireguard_server_private_key.path;
    address = "10.200.200.1/24";
    peers = [
      # scarif host-side wg0 (mgmt overlay: hoth ↔ scarif point-to-point).
      # Used by immich-public-proxy → Immich on 10.200.200.2:2283.
      {
        publicKey = "YmiKIk1BiaAYeInky6A/OVsJy6KBX+0DTwD+bw7yeyY=";
        allowedIPs = [ "10.200.200.2/32" ];
      }
      # Future second peer for Transmission egress (scarif netns wg_client).
      # Generate a NEW keypair when re-enabling Transmission, then uncomment:
      # {
      #   publicKey = "<scarif-netns-pubkey>";
      #   allowedIPs = [ "10.200.200.3/32" ];
      # }
    ];
  };
}
