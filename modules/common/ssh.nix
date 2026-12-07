# SSH configuration
{ ... }:

{
  services.openssh = {
    enable = true;
    ports = [ 69 ];
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
    };
  };
}
