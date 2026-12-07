{ inputs, ... }:

{
  age.secrets.tailscale_auth_key = {
    file = "${inputs.secrets}/tailscale_auth_key.age";
    mode = "0400";
  };

  age.secrets.cloudflare_api_token = {
    file = "${inputs.secrets}/cloudflare_api_token.age";
    mode = "0400";
  };

  age.secrets.konae_cloudflare_api_token = {
    file = "${inputs.secrets}/konae_cloudflare_api_token.age";
    mode = "0400";
  };

  age.secrets.scrapy_bot_env = {
    file = "${inputs.secrets}/scrapy_bot_env.age";
    mode = "0400";
  };

  age.secrets.immich_proxy_cookie_secret = {
    file = "${inputs.secrets}/immich_proxy_cookie_secret.age";
    mode = "0400";
  };

  age.secrets.konae_storage = {
    file = "${inputs.secrets}/konae_storage.age";
    mode = "0400";
  };

  age.secrets.konae_env = {
    file = "${inputs.secrets}/konae_env.age";
    mode = "0400";
  };

  age.secrets.wireguard_server_private_key = {
    file = "${inputs.secrets}/wireguard_server_private_key.age";
    mode = "0400";
  };
}
