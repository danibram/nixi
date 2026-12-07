# Update Immich and deploy scarif from macOS

Operating guide for the "bump Immich and deploy the NAS" flow from the Mac,
and for what to do when Nix on the Mac is broken.

## Normal flow

Immich comes from `pkgsUnstable.immich` (the flake's `nixpkgs-unstable` input,
currently pointing at `nixos-unstable-small`). Updating Immich means updating
that input. The recipes below build on scarif, so the Mac needs no Nix.

```bash
cd <this repo>

# 1. Bump only the unstable input (stable nixpkgs stays put). Runs on scarif
#    and writes flake.lock here.
just lock --update-input nixpkgs-unstable

# 2. Build on scarif and list package changes; the immich line shows the new version
just diff scarif

# 3. Deploy with the scarif-deploy key
just deploy scarif

# 4. Check
ssh luke@scarif 'systemctl status immich-server --no-pager | head -5'
# and open https://photos.local.dbr.io → Settings → About → version
```

Commit `flake.lock` after the deploy. Only `immich` and `immich-go`
(`hosts/scarif/binaries.nix`) use `pkgsUnstable`, so bumping that input is low
risk for the rest of the system.

## Typical macOS problem: `command not found: nix`

This matters for the recipes that still need Nix on the Mac: `just switch-mac`,
`just bootstrap-mac`, `just install-hoth` and `just rekey`.

After a macOS update or an odd reboot, the APFS volume **"Nix Store"**
(encrypted, passphrase in the System Keychain) sometimes does not mount.
Symptoms: `nix` does not exist and `/nix` is an empty directory.

Diagnosis:

```bash
ls /nix/                      # empty → not mounted
diskutil list | grep -i nix   # the "Nix Store" volume exists (e.g. disk3s7)
mount | grep -i nix           # nothing → confirmed
```

Fix (needs interactive sudo):

```bash
# Restart the daemon that unlocks and mounts the volume
sudo launchctl kickstart -k system/org.nixos.darwin-store
ls /nix/store | head          # should list paths

# If it says `Could not find service ... in domain for system`, the plist exists
# but launchd unloaded it (common after a macOS update). Bootstrap it:
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.darwin-store.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.nix-daemon.plist

# If the daemon cannot do it, unlock by hand:
sudo diskutil apfs unlockVolume "Nix Store"   # passphrase in Keychain Access → System
```

You may also need to restart the Nix daemon afterwards:

```bash
sudo launchctl kickstart -k system/org.nixos.nix-daemon
```

If `kickstart` returns `Could not find service`, load the daemon first:

```bash
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.nix-daemon.plist
```

Check the mount and both services before repeating a `bootstrap` that returns
`Bootstrap failed: 5: Input/output error`. That error alone does not confirm
that the volume is still unmounted:

```bash
diskutil info /nix
launchctl print system/org.nixos.darwin-store
launchctl print system/org.nixos.nix-daemon
/nix/var/nix/profiles/default/bin/nix --version
```

If the terminal still cannot find `nix` after the mount, load its environment:

```bash
source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
```

## Post-deploy checklist

```bash
ssh luke@scarif 'systemctl is-active immich-server immich-machine-learning'
curl -s https://photos.local.dbr.io/api/server/version   # over Tailscale
```

If Immich does not start after a major version jump, read
`journalctl -u immich-server`. The database migrations run at startup and take
a while on large versions.
