# Actualizar Immich y desplegar scarif desde macOS

Guía operativa para el flujo "bump de Immich + deploy del NAS" desde el Mac,
incluyendo qué hacer cuando el Nix local está roto.

## Flujo normal (nix local funcionando)

Immich viene de `pkgsUnstable.immich` (input `nixpkgs-unstable` del flake,
actualmente apuntando a `nixos-unstable-small`). Actualizar Immich = actualizar
ese input:

```bash
cd ~/htdocs/nas/nixi

# 1. Bump solo del input unstable (no toca nixpkgs estable)
nix flake update nixpkgs-unstable

# 2. Verificar qué versión de Immich trae el nuevo lock
nix eval .#nixosConfigurations.scarif.config.services.immich.package.version --raw

# 3. Desplegar con la clave de scarif-deploy
just deploy-scarif

# 4. Verificar
ssh luke@scarif 'systemctl status immich-server --no-pager | head -5'
# y abrir https://photos.local.dbr.io → Ajustes → Acerca de → versión
```

Solo `immich` e `immich-go` (hosts/scarif/binaries.nix) usan `pkgsUnstable`,
así que el bump del input es de bajo riesgo para el resto del sistema.

## Problema típico en macOS: `command not found: nix`

Tras un update de macOS o un reinicio raro, el volumen APFS **"Nix Store"**
(cifrado, passphrase en el System Keychain) a veces no se monta. Síntomas:
`nix` no existe, `/nix` es un directorio vacío.

Diagnóstico:

```bash
ls /nix/                      # vacío → no montado
diskutil list | grep -i nix   # el volumen "Nix Store" existe (p.ej. disk3s7)
mount | grep -i nix           # nada → confirmado
```

Arreglo (necesita sudo interactivo):

```bash
# Relanza el daemon que desbloquea y monta el volumen
sudo launchctl kickstart -k system/org.nixos.darwin-store
ls /nix/store | head          # debería listar paths

# Si dice `Could not find service ... in domain for system`, el plist existe
# pero launchd lo descargó (típico tras un update de macOS). Bootstrap:
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.darwin-store.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.nix-daemon.plist

# Si el daemon no lo consigue, desbloqueo manual:
sudo diskutil apfs unlockVolume "Nix Store"   # passphrase en Keychain Access → System
```

Después puede hacer falta también relanzar el daemon de nix:

```bash
sudo launchctl kickstart -k system/org.nixos.nix-daemon
```

Si `kickstart` devuelve `Could not find service`, carga primero el daemon:

```bash
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.nix-daemon.plist
```

Comprueba el montaje y ambos servicios antes de repetir un `bootstrap` que
devuelva `Bootstrap failed: 5: Input/output error`. Ese error por sí solo no
confirma que el volumen siga desmontado:

```bash
diskutil info /nix
launchctl print system/org.nixos.darwin-store
launchctl print system/org.nixos.nix-daemon
/nix/var/nix/profiles/default/bin/nix --version
```

Si el terminal todavía no encuentra `nix` después del montaje, carga su entorno:

```bash
source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
```

## Plan B: hacerlo todo desde scarif (sin nix local)

Si el nix del Mac está roto y no puedes arreglarlo ya, scarif tiene nix y
puede hacer el bump del lock y el build. Solo el `switch` final necesita sudo.

```bash
# 1. Copiar el repo a scarif (los flakes solo ven archivos git-tracked,
#    así que rsync incluye .git)
rsync -a --delete --exclude 'terraform/.terraform' \
  ~/htdocs/nas/nixi/ luke@scarif:/tmp/nixi-update/

# 2. Actualizar el lock allí (git no está en el PATH de luke → nix shell)
ssh luke@scarif 'cd /tmp/nixi-update && \
  nix shell nixpkgs#git -c nix flake update nixpkgs-unstable'

# 3. Verificar versión de Immich con el nuevo lock
ssh luke@scarif 'cd /tmp/nixi-update && \
  nix eval .#nixosConfigurations.scarif.config.services.immich.package.version --raw'

# 4. Traer el lock actualizado de vuelta al repo (¡commitéalo!)
scp luke@scarif:/tmp/nixi-update/flake.lock ~/htdocs/nas/nixi/flake.lock

# 5. Construir el sistema en scarif y guardar la ruta de la generación
closure=$(ssh luke@scarif 'cd /tmp/nixi-update && \
  nix build .#nixosConfigurations.scarif.config.system.build.toplevel --no-link --print-out-paths')

# 6. Activar con la cuenta de despliegue
just ssh-scarif "sudo -n nixos-rebuild switch --store-path '$closure'"
```

Notas del plan B:

- El warning `Git tree '/tmp/nixi-update' is dirty` es normal (el lock recién
  modificado cuenta como dirty) e inofensivo.
- Si cuando arregles el nix local vuelves a desplegar con `just deploy-scarif`,
  asegúrate de haber traído el `flake.lock` de vuelta (paso 4); si no,
  desplegarías el lock viejo y "desactualizarías" Immich.
- Limpieza opcional: `ssh luke@scarif 'rm -rf /tmp/nixi-update'`.

## Checklist post-deploy

```bash
ssh luke@scarif 'systemctl is-active immich-server immich-machine-learning'
curl -s https://photos.local.dbr.io/api/server/version   # vía Tailscale
```

Si Immich no arranca tras un salto de versión mayor, mirar
`journalctl -u immich-server` — las migraciones de DB corren al arrancar y
tardan un poco en versiones grandes.
