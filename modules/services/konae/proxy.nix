{ cfg, access }:

assert access == "public" || (builtins.isList access && access != [ ]);

let
  upstream = "127.0.0.1:${toString cfg.port}";
  # A pooled connection can deliver a new POST to the retiring process after it stops accepting.
  forward = if cfg.socketActivation then ''
    reverse_proxy ${upstream} {
      transport http {
        keepalive off
      }
    }
  '' else "reverse_proxy ${upstream}";
  proxy = if access == "public" then forward else ''
    @private remote_ip ${builtins.concatStringsSep " " access}
    handle @private {
      ${forward}
    }
    handle {
      respond 403
    }
  '';
in
{
  inherit proxy;
  site = zone: {
    useACMEHost = zone;
    extraConfig = proxy;
  };
}
