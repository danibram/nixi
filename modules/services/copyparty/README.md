# Copyparty on scarif and hoth

Scarif serves the root of the 2 TB disk, mounted at `/mnt/media`. Your account
signs in at `files.local.dbr.io` over Tailscale. Family members open links under
`https://files.dbr.io/s/`, which hoth forwards to scarif over WireGuard.

The private account has full permissions with `accountAccess = "admin"`.
It can read, upload, copy, move, rename and delete files, see hidden files
and administer copyparty. `"upload"` allows reading and uploading, and `"read-only"` only reading. The
container mounts the disk read-write and an ACL lets its UID 1000 create
files at the root. The module keeps the owner and permissions of existing
files. New folders inherit that ACL. Links, sessions and indexes
persist in `/mnt/docker/copyparty/config`, on the SSD. The official image is
pinned to version 1.20.26 and its digest.

## What each file configures

| File | Responsibility |
| --- | --- |
| `default.nix` | Scarif service, container, secret, theme, guide, private access and WireGuard gateway. |
| `program-config.nix` | Generates the copyparty configuration, allowed accounts, permissions, state and links. |
| `public-proxy.nix` | Adds the public domain to Caddy on hoth. |
| `share-routes.nix` | Generates the public policy that hoth and the scarif gateway apply. |
| `theme/` | Family theme: `family.css`, icons (`icons.css`) and Spanish UI text (`archivos.js`). |
| `family-README.md` | Short download guide, shown below the file list. |

The hosts only enable the modules and point at the disk path and the domains.
Nix generates the program files; there are no Caddyfiles or `.conf` files to
edit on the servers.

## Private and public access

Private access requires a Tailscale connection. Copyparty also restricts the
`dbr` account to the allowed private addresses. Caddy sends the client IP to the
container; copyparty accepts that header only from loopback or the Podman bridge
gateway, `10.88.0.1` by default.

The scarif gateway listens on `10.200.200.2:3924` and admits only hoth at
`10.200.200.1`. The container listens on port 3923, published only on loopback.
Hoth rewrites the `Host` header to the upstream address so that Caddy on
scarif picks that gateway, even though the browser visits `files.dbr.io`.

The public policy allows `/s/<code>/` links plus the CSS and static assets the
page needs. It blocks general paths, management operations, unknown parameters
and write methods. POST is allowed on links only for multipart forms up to
64 KB, which the password screen uses. Choose read-only when you create links
for the family. The permissions of your private account do not pass to the
recipient of a link. Each link has its own permissions.

Expired or revoked links stop allowing new downloads. The proxy answers with
`Cache-Control: private, no-store` so no cache keeps serving them afterwards.
A download already in progress can finish, and files the recipient saved stay
on their device.

## Account and secret

`copyparty_accounts.age` in nixi-private (cloned at `secrets/`) holds the `dbr`
account with a random initial password. Only the deployer and scarif can
decrypt it. The module declares the agenix secret and mounts it read-only inside
the container.

To change the password, edit the secret with agenix from the repo root.

```sh
cd secrets
nix run github:ryantm/agenix -- -i ~/.ssh/scarif_ed25519 -e copyparty_accounts.age
```

The content has this format. Replace the sample text with your password.

```text
[accounts]
  dbr: password
```

After the deploy you can read the initial account on scarif.

```sh
ssh luke@scarif 'cat /run/agenix/copyparty_accounts'
```

## Deploy

Use the `Justfile` recipes to apply changes to the hosts.

1. Create a DNS record for `files.dbr.io` that points at hoth. If you use the
   Cloudflare proxy, avoid rules that force caching of the links.
2. Make `files.local.dbr.io` resolve to scarif's Tailscale IP,
   `100.109.74.44`, without the Cloudflare proxy. A record for this exact name
   keeps it from inheriting the LAN IP of the `*.local.dbr.io` wildcard. If it
   points at `10.0.0.2`, a device at home can come in over the LAN even with
   Tailscale connected and get a 403. The portal requires a Tailscale connection.
3. Run `just diff scarif` and `just diff hoth`, then deploy scarif before hoth.

```sh
just deploy scarif
just deploy hoth
```

Check the private account, create a link with a password and an expiry, and open
it without Tailscale. The root `https://files.dbr.io/` must answer 404. If the
private account refuses to sign in, check the real Podman gateway; you can set
`trustedProxyAddresses` in the module.

The module installs `README.md` at the disk root only if no file or link with
that name exists. It does not overwrite an existing guide. Copy the guide into
the subfolders you want to share if they should show it too. You can turn off
the install with `installGuide = false`.

## Local UI preview

Download `copyparty-sfx.py` from the
[official 1.20.26 release](https://github.com/9001/copyparty/releases/tag/v1.20.26).
From the repo root, run:

```sh
bash modules/services/copyparty/preview.sh /path/to/copyparty-sfx.py
```

Open <http://127.0.0.1:3929/> with `demo` and `demo-local` (admin) or with `familia` and
`familia-local` (read-only). The preview uses sample files with realistic names
and sizes, allows creating links and starts from fresh state on every run. Ctrl+C
stops the server. It shows the whole UI; the public policy is tested separately
with Caddy.

## Theme and updates

The active theme files match [revision `afefefa` of Archivos](https://github.com/danibram/copyparty-family-theme/tree/afefefa259bf4d658de50c0ae24eb529b0bd511d/theme).

Copyparty loads the theme through two official options: `html-head-s` for the CSS
(`icons.css` + `family.css`, also in the Markdown viewer) and `js-browser` for
`archivos.js`. The theme does not change copyparty's HTML; the CSS rearranges it
and the JS only adds text, attributes and icons:

- Header with the permissions of the current volume. Settings and the move, cut
  and delete actions are visible only to admins.
- List with a keyboard-accessible select button per row, icons by type, readable
  sizes (`ui-filesz: 7`) and dates such as "Hoy, 20:20" or "3 oct". The ISO text
  stays in the cell so copyparty sorts the same way.
- Floating bottom bar with "Descargar", "Descargar en ZIP", "Descargar todo" and
  "Compartir"; on mobile it spans the full width.
- Upload, new folder and share dialogs are translated. The `#sh_vp` field of the
  share dialog is left alone because copyparty reads it again when sharing the folder.
- `/s/<code>/` links hide the tree, the internal path and the sign-in, and
  show "Compartido contigo".
- The password screen of a link uses the login design and hides copyparty's
  "403", which appears both on arrival and after a wrong password.
- The embedded README lives in a sandboxed iframe; `archivos.js` adds its own
  style before copyparty creates the iframe.
- A click on the empty part of a row selects or deselects it; the name opens it.
- Folders show without the trailing `/`. The slash stays in a hidden `span`,
  so the text copyparty reads does not change.
- Loading shows as a thin bar at the top edge instead of the 🌲.
- On mobile the header is a single bar (title, role and sign-out), the toolbar
  scrolls sideways and the text viewer uses a row of icons.

Copyparty replaces the page with its error screen on any exception, so every
step of `archivos.js` is wrapped in `try/catch`. If a new copyparty version
changes an id, the theme loses that detail but the app keeps working.
The π console is hidden with `ui-norepl`. The CSP allows scripts with a nonce
and blocks `eval`.

`sensible.css` is no longer loaded; it stays as a reference for the Sensible
translations.

After updating copyparty, check the download menu, ZIP folders, passwords,
expiry, revocation and public path blocking. Extend the list of public
parameters only when a tested read feature needs it.

## Validation done

On 12 October 2026 both hosts were evaluated and `nix flake check --no-build`
passed. Only their Caddyfiles were built, and each was checked with the Caddy
package its configuration selects.

A local copyparty 1.20.25 instance with Caddy tested file downloads, ZIP
folders, passwords through the URL and the browser form, revocation and a real
one-minute expiry. It also tested blocking of general paths, administration,
encoded parameters, disallowed methods and access to other files from a link
that shares a single file. Download responses carried the header that prevents
caching.

The 12 October 2026 deploy activated both hosts through the recipes the
`justfile` had at the time. An A record for `files.dbr.io` pointing at hoth was
created, with the Cloudflare proxy on. The private portal answered 200 over
Tailscale and 403 from the LAN. Downloading the guide and the theme worked
through Cloudflare; the public root and the admin paths answered 404.
The protected download returned the same 607 bytes as the original guide,
with `Cache-Control: private, no-store`. Revoking a link was also tested over
the full path through Cloudflare.
A one-minute protected link stopped downloading and answered 403 when it expired.

The configuration with private uploads passed `just check` (a recipe that no
longer exists). A local test with that configuration uploaded a file by
multipart from the private account and confirmed that a read link refused the
upload with 403. After the scarif deploy a real upload to the disk, a download
of the same file through Cloudflare and the refusal of writes on its public
read link were verified. The test link was revoked and the uploaded file removed.

The admin configuration passed `just check` and a local test of copy, rename
and delete. A read link refused those three operations with 403.

The image loads every `.conf` file mounted at `/cfg` on its own. Do not add the
same files with `-c` arguments, because that would duplicate the volumes. The
unit that installs the guide stays active after it finishes so the container
can restart.
