# Telegram bot credentials for the `notify` command. Only root callers use it.
{ config, inputs, ... }:

{
  age.secrets.telegram_api_key = {
    file = "${inputs.secrets}/telegram_api_key.age";
    mode = "0400";
  };

  age.secrets.telegram_channel_id = {
    file = "${inputs.secrets}/telegram_channel_id.age";
    mode = "0400";
  };

  services.telegram-notify = {
    enable = true;
    apiKeyFile = config.age.secrets.telegram_api_key.path;
    chatIdFile = config.age.secrets.telegram_channel_id.path;
    commandName = "notify";
    hostName = config.networking.hostName;
  };
}