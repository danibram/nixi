# Generate the same public policy for hoth and scarif's WireGuard gateway.
{ upstream, realIpHeader ? "{client_ip}", upstreamHost ? null }:
''
  header {
    Cache-Control "private, no-store"
    defer
  }

  @badQuery expression !{http.request.uri.query}.matches('^((k|pw|v|b|ls|tree|doc|zip|tar|dl|txt|mime|th|_|qr|raw|cache|sort|ts|sz|ext|pre|ce)(=[^&]*)?(&|$))*$')
  handle @badQuery {
    respond 404
  }

  @share {
    path_regexp share ^/s/[A-Za-z0-9_-]+(/.*)?$
    method GET HEAD
  }
  handle @share {
    reverse_proxy ${upstream} {
      ${if upstreamHost == null then "" else "header_up Host ${upstreamHost}"}
      header_up X-Real-IP ${realIpHeader}
      header_up X-Forwarded-Proto https
      header_up -Authorization
      header_up -PW
      header_up -X-Password
    }
  }

  @shareLogin {
    path_regexp login ^/s/[A-Za-z0-9_-]+(/.*)?$
    method POST
    header Content-Type multipart/form-data*
  }
  handle @shareLogin {
    request_body {
      max_size 64KB
    }
    reverse_proxy ${upstream} {
      ${if upstreamHost == null then "" else "header_up Host ${upstreamHost}"}
      header_up X-Real-IP ${realIpHeader}
      header_up X-Forwarded-Proto https
      header_up -Authorization
      header_up -PW
      header_up -X-Password
    }
  }

  @assets {
    path /.cpr/w/* /.cpr/ico/* /.theme/sensible-family.css /.theme/archivos.js
    method GET HEAD
  }
  handle @assets {
    reverse_proxy ${upstream} {
      ${if upstreamHost == null then "" else "header_up Host ${upstreamHost}"}
      header_up X-Real-IP ${realIpHeader}
      header_up X-Forwarded-Proto https
      header_up -Authorization
      header_up -PW
      header_up -X-Password
    }
  }

  handle {
    respond 404
  }
''
