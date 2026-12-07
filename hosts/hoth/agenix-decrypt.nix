{ ... }:

## Use the same key copied in nixos-anywhere
{
  services.openssh = {
    enable = true;
    hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
  };

  age.identityPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
}