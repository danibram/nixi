# Plan: migrar dotfiles a scarif (y hoth)

**Estado**: borrador, NO ejecutar todavía. Scarif está desplegado en producción.

## Objetivo

Hoy `modules/dots/{git,starship,zsh}` solo se importan desde `users/dbr` para el host `mac` (darwin). Queremos poder importar los mismos módulos desde un user en NixOS (scarif, hoth) sin duplicar configuración.

## Qué es reutilizable y qué no

| Módulo | ¿Reutilizable tal cual? | Notas |
|---|---|---|
| `dots/git` | ✅ Sí | `~/.gitignore_global` y `~/.gitconfig_local` se expanden por home-manager en el HOME correcto |
| `dots/starship` | ✅ Sí | Es un TOML puro, no depende de plataforma |
| `dots/zsh` | ⚠️ Parcial | El esqueleto actual es agnóstico, pero al migrar aliases (`eza`, `bat`…) habrá que asegurar que esos paquetes existan en el host (`home.packages` o instalados via nix) |
| `hosts/mac/*` | ❌ No | Homebrew, casks, `system.defaults` — todo darwin-only |

## Qué tendrías que añadir en scarif

1. **Importar home-manager en el flake**: ya hecho (lo añadimos al añadir el Mac).
2. **Activar home-manager como módulo NixOS** en el `mkHost`:
   - Añadir en `lib/mkHost.nix` la opción de cargar `inputs.home-manager.nixosModules.home-manager`.
   - Hacerlo opcional via parámetro `enableHomeManager` para no forzarlo en hoth si no quieres.
3. **Crear el user `dbr` en scarif**:
   - `hosts/scarif/users.nix` añade `users.users.dbr = { isNormalUser = true; ... };`
   - El módulo del flake monta `home-manager.users.dbr = import ../../users/dbr;`
4. **Asegurar que los paquetes que asuman los dots existen**:
   - Si `dots/zsh` acaba referenciando `eza`/`bat`/`zoxide`, ponerlos en `home.packages` dentro de `users/dbr/default.nix` (via nixpkgs, no brew).

## Riesgos identificados

- `users/dbr/default.nix` no especifica `home.homeDirectory` — en darwin home-manager lo deduce (`/Users/dbr`), en nixos también (`/home/dbr`). **Verificar** durante el sandbox en hoth que no se queja.
- `programs.git.settings."difftool \"sourcetree\""` referencia rutas de `/Applications/...` que no existen en linux. Git ignora secciones que apunten a binarios inexistentes (no rompe), pero queda un poco sucio. Opción: extraer esa parte a `dots/git/darwin-only.nix` y cargarlo condicionalmente.
- Scarif corre como server 24/7. Cualquier cambio en su closure significa rebuild + posible downtime de servicios. Hay que minimizar el ámbito del primer switch (solo añadir el user, no servicios).

## Plan en pasos (cuando decidas ejecutar)

### Fase 0 — preparación (sin tocar scarif)

- [ ] Refactorizar `lib/mkHost.nix` para aceptar `enableHomeManager :: bool` (default `false`) y cargar el módulo cuando esté en `true`.
- [ ] Verificar que `darwinConfigurations.mac` sigue evaluando con el mismo hash tras el refactor.

### Fase 1 — sandbox en hoth

- [ ] Activar `enableHomeManager = true` solo en hoth en `flake.nix`.
- [ ] Crear `hosts/hoth/users.nix` (o extender el existente) con `users.users.dbr` declarado.
- [ ] Añadir en hoth la importación de `users/dbr` vía home-manager.
- [ ] Si `dots/zsh` introduce aliases, añadir paquetes correspondientes en `users/dbr` (vía `home.packages`).
- [ ] `just dry HOST=hoth` y revisar diff.
- [ ] `just switch HOST=hoth` y verificar:
  - [ ] El user dbr existe (`getent passwd dbr`).
  - [ ] Shell de login es zsh y starship arranca.
  - [ ] `git config --get user.email` devuelve el correcto.
- [ ] Probar que el resto de servicios de hoth siguen sanos.

### Fase 2 — scarif (producción)

Sólo después de fase 1 estable durante varios días.

- [ ] Repetir fase 1 paso a paso pero apuntando a scarif.
- [ ] **Antes del switch**: `just dry HOST=scarif` y revisar línea por línea el diff. Si tocara más de lo esperado, parar y diagnosticar.
- [ ] `just switch HOST=scarif`.
- [ ] Smoke test: SSH dentro como `dbr`, comprobar shell + git + prompt.

## Checklist pre-deploy en cualquier host

- [ ] El usuario `dbr` ya existe en el host O su creación es parte del switch (atención a UID/GID si hay ficheros suyos en disco).
- [ ] Si hay datos previos en `/home/dbr/.zshrc` o similar, home-manager se quejará al instalar. Hacer backup y borrar antes:
  ```
  mv ~/.zshrc ~/.zshrc.before-hm 2>/dev/null || true
  ```
- [ ] `home.stateVersion` conserva la versión con la que se inicializó el perfil de Home Manager.
- [ ] No hay módulos que asuman binarios darwin-only sin guardia condicional.

## Notas

- El refactor de `dots/git` a sintaxis `settings.*` (en vez de `extraConfig`) ya es compatible con home-manager moderno en nixos y darwin.
- Si en el futuro quieres un subset distinto para servers (sin VS Code editor, por ejemplo), crear `users/dbr/server.nix` que importe solo los dots aplicables.
