{ accountName, publicDomain, accountAccess ? "read-only", listenPort ? 3923, stateDir ? "/state", mediaDir ? "/media", themeDir ? "/theme", trustedProxyAddresses ? [ "127.0.0.1/32" "10.88.0.1/32" ] }:
''
    [global]
      i: 0.0.0.0
      p: ${toString listenPort}
      http-only
      name: Archivos
      lang: spa
      theme: 3
      rcm: yy
      ui-filesz: 7
      html-head-s: <link rel="stylesheet" href="/.theme/sensible-family.css?ce">
      js-browser: /.theme/archivos.js
      ui-norepl
      csp-ui: script-src 'nonce-{{ js_nonce }}'; worker-src 'self'
      usernames
      shr: /s
      shr-site: https://${publicDomain}/
      shr-adm: ${accountName}
      e2d
      hist: ${stateDir}/history
      shr-db: ${stateDir}/shares.db
      ses-db: ${stateDir}/sessions.db
      rproxy: 1
      xff-hdr: x-real-ip
      xff-src: ${builtins.concatStringsSep "," trustedProxyAddresses}
      ipr: 100.64.0.0/10,fd7a:115c:a1e0::/48,127.0.0.1/32=${accountName}
      no-bauth
      no-thumb
      no-robots
      ah-alg: scrypt

    [/]
      ${mediaDir}
      accs:
        ${if accountAccess == "admin" then "A" else if accountAccess == "upload" then "rw" else "r"}: ${accountName}
      flags:
        noscript
        xdev
        xvol
        shr_who: auth

    [/.theme]
      ${themeDir}
      accs:
        r: *
      flags:
        shr_who: no
  ''
