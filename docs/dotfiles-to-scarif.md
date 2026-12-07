# Plan: bring the dotfiles to scarif

**Status**: draft, do NOT run yet. Scarif is in production.

## Goal

Import the same `modules/dots/{git,starship,zsh}` modules from a user on NixOS
without duplicating configuration.

## Where things stand

- `flake.nix` loads `home-manager.nixosModules.home-manager` on every NixOS host
  (the `common` list), so no host needs a switch to turn it on.
- Hoth already runs a home-manager profile: `hosts/hoth/default.nix` imports
  `users/luke`, which uses `dots/starship` and `dots/zsh` but not `dots/git`.
- The Mac imports `users/dbr` through `lib/mkDarwin.nix`.
- Scarif loads the module but declares no `home-manager.users`.

## What is reusable and what is not

| Module | Reusable as is? | Notes |
|---|---|---|
| `dots/git` | Partly | `~/.gitignore_global` and `~/.gitconfig_local` expand in the right HOME, but the editor is `code --wait` and the Sourcetree diff and merge tools point at `/Applications/...`. That is why `users/luke` sets its own `programs.git`. |
| `dots/starship` | Yes | Plain TOML, no platform dependency. Already in use on hoth. |
| `dots/zsh` | Yes, with packages | It uses `eza`, `bat`, `zoxide` and `fzf`; the module installs them through home-manager. Already in use on hoth. |
| `hosts/mac/*` | No | Homebrew, casks, `system.defaults`: all darwin-only. |

## What scarif needs

1. **Choose the user** (open decision). The original plan created a `dbr`
   user, which needs its own UID and a `users.users.dbr` declaration.
   Scarif's main user is `luke` (uid 1000, fish as its shell, see
   `hosts/scarif/users.nix`), so reusing `users/luke` as hoth does is another
   option.
2. **Wire the profile** in `hosts/scarif/default.nix`. With `luke`, the same
   block as hoth:
   ```nix
   home-manager = {
     useGlobalPkgs = true;
     useUserPackages = true;
     extraSpecialArgs = { username = "luke"; };
     users.luke = import ../../users/luke;
   };
   ```
3. **Pick the login shell** (open decision). `dots/zsh` only takes effect with
   zsh as the login shell. Switching luke from fish to zsh on scarif needs
   `shell = pkgs.zsh` in `common.users.main` and `programs.zsh.enable = true`,
   as hoth does.

## Risks

- `users/dbr/default.nix` does not set `home.homeDirectory`. Home-manager reads
  it from the system module (`/Users/dbr` on darwin, `/home/dbr` on NixOS).
  **Check** on the first NixOS switch that it does not complain. `users/luke`
  sets it explicitly, so hoth does not prove this.
- Scarif runs 24/7. Any change to its closure means a rebuild and possible
  service downtime. Keep the first switch small: only the profile, no services.

## Steps (when you decide to run it)

- [ ] Make the changes above.
- [ ] `just diff scarif` and read the diff line by line. If it touches more than
      expected, stop and find out why.
- [ ] `just trial scarif`, then check:
  - [ ] The login shell is the one you chose and starship starts.
  - [ ] `git config --get user.email` returns the right address.
  - [ ] Scarif's services are still healthy.
- [ ] `just confirm scarif` to keep it, or let the trial roll back after 5 minutes.

## Pre-deploy checklist on any host

- [ ] The user already exists on the host OR its creation is part of the switch
      (watch the UID/GID if it already owns files on disk).
- [ ] If `~/.zshrc` or similar files already exist, home-manager refuses to
      install over them. Back them up and remove them first:
  ```
  mv ~/.zshrc ~/.zshrc.before-hm 2>/dev/null || true
  ```
- [ ] `home.stateVersion` keeps the version the Home Manager profile started with.
- [ ] No module assumes darwin-only binaries without a conditional guard.

## Notes

- `dots/git` uses the `settings.*` syntax (not `extraConfig`), which current
  home-manager supports on NixOS and darwin.
- If servers ever need a different subset (no VS Code editor, for example),
  create `users/dbr/server.nix` that imports only the dots that apply.
