# Copyparty en scarif y hoth

Scarif sirve la raíz del disco de 2 TB, montada en `/mnt/media`. Tu cuenta entra
por `files.local.dbr.io` a través de Tailscale. Los familiares abren enlaces bajo
`https://files.dbr.io/s/`, que hoth reenvía a scarif por WireGuard.

La cuenta privada tiene permisos completos con `accountAccess = "admin"`.
Puede leer, subir, copiar, mover, renombrar y borrar archivos, ver archivos ocultos
y administrar copyparty. `"upload"` permite leer y subir, y `"read-only"` solo leer. El
contenedor monta el disco con escritura y una ACL permite a su UID 1000 crear
archivos en la raíz. El módulo conserva el propietario y los permisos de los
archivos existentes. Las carpetas nuevas heredan esa ACL. Los enlaces, sesiones e índices
persisten en `/mnt/docker/copyparty/config`, en el SSD. La imagen oficial está
fijada a la versión 1.20.26 y a su digest.

## Qué configura cada archivo

| Archivo | Responsabilidad |
| --- | --- |
| `default.nix` | Servicio de scarif, contenedor, secreto, tema, guía, acceso privado y gateway WireGuard. |
| `program-config.nix` | Genera la configuración de copyparty, cuentas permitidas, permisos, estado y enlaces. |
| `public-proxy.nix` | Añade el dominio público a Caddy en hoth. |
| `share-routes.nix` | Genera la política pública que aplican hoth y el gateway de scarif. |
| `theme/` | Tema familiar: `family.css`, iconos (`icons.css`) y textos en español (`archivos.js`). |
| `family-README.md` | Guía corta para descargar, mostrada bajo la lista. |

Los hosts solo activan los módulos y señalan la ruta del disco y los dominios.
Nix genera los archivos de los programas; no hay que editar Caddyfiles ni archivos
`.conf` en los servidores.

## Acceso privado y público

El acceso privado exige una conexión de Tailscale. Copyparty restringe también la
cuenta `dbr` a las direcciones privadas permitidas. Caddy envía la IP del cliente
al contenedor; copyparty solo acepta esa cabecera desde loopback o el gateway del
puente de Podman, que por defecto es `10.88.0.1`.

El gateway de scarif escucha en `10.200.200.2:3924` y admite únicamente a hoth en
`10.200.200.1`. El contenedor escucha en el puerto 3923 publicado solo en loopback.
Hoth cambia la cabecera `Host` a la dirección del upstream para que Caddy en
scarif seleccione ese gateway, aunque el navegador visite `files.dbr.io`.

La política pública permite enlaces `/s/<código>/`, el CSS y los recursos estáticos
que necesita la página. Bloquea las rutas generales, las operaciones de gestión,
los parámetros desconocidos y los métodos de escritura. POST queda permitido en
los enlaces solo para formularios multipart de hasta 64 KB, que usa la pantalla
de contraseña. Selecciona solo lectura al crear enlaces para la familia.
Los permisos de tu cuenta privada no se conceden automáticamente al destinatario
de un enlace. Cada enlace tiene sus propios permisos.

Los enlaces caducados o revocados dejan de permitir nuevas descargas. El proxy
responde con `Cache-Control: private, no-store` para evitar que una caché siga
sirviéndolos después. Una descarga ya iniciada puede terminar y los archivos que
el destinatario haya guardado permanecen en su dispositivo.

## Cuenta y secreto

`secrets/copyparty_accounts.age` contiene la cuenta `dbr` con una contraseña
inicial aleatoria. Solo el deployer y scarif pueden descifrarlo. El módulo declara
el secreto de agenix y lo monta en modo lectura dentro del contenedor.

Para cambiar la contraseña, edita el secreto con agenix desde la raíz del repo.

```sh
cd secrets
nix run github:ryantm/agenix -- -i ~/.ssh/scarif_ed25519 -e copyparty_accounts.age
```

El contenido tiene este formato. Sustituye el texto de ejemplo por tu contraseña.

```text
[accounts]
  dbr: contraseña
```

Después del despliegue puedes consultar la cuenta inicial desde scarif.

```sh
ssh luke@scarif 'cat /run/agenix/copyparty_accounts'
```

## Desplegar

Usa las recetas del `justfile` para aplicar cambios en los hosts.

1. Crea un registro DNS para `files.dbr.io` que apunte a hoth. Si usas el proxy de
   Cloudflare, evita reglas que fuercen la caché de los enlaces.
2. Haz que `files.local.dbr.io` resuelva a la IP de Tailscale de scarif,
   `100.109.74.44`, sin proxy de Cloudflare. Un registro específico para este
   nombre evita heredar la IP LAN del wildcard `*.local.dbr.io`. Si apunta a
   `10.0.0.2`, un dispositivo en casa puede entrar por la LAN incluso con
   Tailscale conectado y recibir 403. El portal exige una conexión por Tailscale.
3. Ejecuta `just check` y despliega scarif antes de hoth.

```sh
just deploy-scarif
just deploy-hoth
```

Comprueba la cuenta privada, crea un enlace con contraseña y caducidad, y ábrelo
sin Tailscale. La raíz `https://files.dbr.io/` debe responder 404. Revisa el gateway
real de Podman si la cuenta privada rechaza el inicio de sesión; puedes ajustar
`trustedProxyAddresses` en el módulo.

El módulo instala `README.md` en la raíz del disco solo si no existe ningún archivo
ni enlace con ese nombre. No sobrescribe una guía existente. Copia la guía a las
subcarpetas que quieras compartir si también deben mostrarla. Puedes desactivar
la instalación con `installGuide = false`.

## Prueba local de la interfaz

Descarga `copyparty-sfx.py` de la
[versión oficial 1.20.26](https://github.com/9001/copyparty/releases/tag/v1.20.26).
Desde la raíz del repo, ejecuta lo siguiente.

```sh
bash modules/services/copyparty/preview.sh /ruta/a/copyparty-sfx.py
```

Abre <http://127.0.0.1:3929/> con `demo` y `demo-local` (admin) o con `familia` y
`familia-local` (solo lectura). Usa archivos de ejemplo con nombres y tamaños
realistas, permite crear enlaces y empieza con estado nuevo en cada ejecución. Ctrl+C detiene
el servidor. Esta prueba muestra la interfaz completa; la política pública se
comprueba por separado con Caddy.

## Tema y actualizaciones

Los archivos activos del tema corresponden a la [revisión `afefefa` de Archivos](https://github.com/danibram/copyparty-family-theme/tree/afefefa259bf4d658de50c0ae24eb529b0bd511d/theme).

Copyparty carga el tema con dos opciones oficiales: `html-head-s` para el CSS
(`icons.css` + `family.css`, también en el visor Markdown) y `js-browser` para
`archivos.js`. No cambia el HTML de copyparty; el CSS lo reorganiza y el JS solo
añade textos, atributos e iconos:

- Cabecera con los permisos del volumen actual. Ajustes y las acciones de
  mover, cortar y borrar solo se ven como admin.
- Lista con un botón de selección por fila que admite teclado, iconos por tipo, tamaños legibles
  (`ui-filesz: 7`) y fechas como "Hoy, 20:20" o "3 oct". El texto ISO sigue en la
  celda para que copyparty ordene igual.
- Barra inferior flotante con "Descargar", "Descargar en ZIP", "Descargar todo" y
  "Compartir"; en el móvil ocupa todo el ancho.
- Diálogos de subida, crear carpeta y compartir traducidos. El campo `#sh_vp` del
  diálogo de compartir no se toca porque copyparty lo relee al compartir la carpeta.
- Los enlaces `/s/<código>/` ocultan el árbol, la ruta interna y el acceso, y
  muestran "Compartido contigo".
- La pantalla de contraseña de un enlace usa el diseño del login y oculta el
  "403" de copyparty, que sale igual al llegar y tras una contraseña incorrecta.
- El README incrustado vive en un iframe aislado; `archivos.js` le añade su
  propio estilo antes de que copyparty cree el iframe.
- Un clic en el hueco de una fila la selecciona o deselecciona; el nombre abre.
- Las carpetas se muestran sin la `/` final. La barra queda en un `span` oculto,
  así que el texto que lee copyparty no cambia.
- La carga se indica con una barra fina en el borde superior en lugar del 🌲.
- En el móvil la cabecera es una sola barra (título, rol y salir), la barra de
  herramientas se desliza en horizontal y el visor de texto usa una fila de
  iconos.

Copyparty sustituye la página por su pantalla de error ante cualquier excepción,
así que cada paso de `archivos.js` va envuelto en `try/catch`. Si una versión nueva
de copyparty cambia un id, el tema pierde ese detalle pero la app sigue funcionando.
La consola π está oculta con `ui-norepl`. La política CSP permite los scripts con
nonce y bloquea `eval`.

`sensible.css` ya no se carga; queda como referencia de las traducciones de Sensible.

Después de actualizar copyparty, revisa el menú de descarga, carpetas ZIP,
contraseñas, caducidad, revocación y bloqueo de rutas públicas. Amplía la lista de
parámetros públicos solo cuando una función de lectura comprobada lo necesite.

## Validación realizada

El 12 de octubre de 2026 se evaluaron los dos hosts y pasó
`nix flake check --no-build`. Se construyeron solo sus Caddyfiles y se comprobaron
con el paquete Caddy seleccionado por cada configuración.

Una instancia local de copyparty 1.20.25 y Caddy comprobó descargas de archivos,
carpetas ZIP, contraseña mediante URL y formulario del navegador, revocación y
caducidad real de un minuto. También comprobó el bloqueo de rutas generales,
administración, parámetros codificados, métodos no permitidos y acceso a otros
archivos desde un enlace que comparte uno solo. Las respuestas de descarga
incluyeron la cabecera que impide su almacenamiento en caché.

El despliegue del 12 de octubre de 2026 activó ambos hosts mediante las recetas
del `justfile`. Se creó el registro A de `files.dbr.io` apuntando a hoth, con el
proxy de Cloudflare activo. El portal privado respondió 200 por Tailscale y 403
desde la LAN. La descarga de la guía y el tema funcionaron por Cloudflare; la raíz
pública y las rutas de administración respondieron 404.
La descarga protegida devolvió los mismos 607 bytes que la guía original,
con `Cache-Control: private, no-store`. También se comprobó la revocación de
un enlace por el recorrido completo con Cloudflare.
Un enlace protegido de un minuto dejó de descargar y respondió 403 al caducar.

La configuración con subidas privadas pasó `just check`. Una prueba local con
esa configuración subió un archivo por multipart desde la cuenta privada y
comprobó que un enlace de lectura rechazaba la subida con 403. Después del
despliegue de scarif se verificó una subida real al disco, la descarga del mismo
archivo por Cloudflare y el rechazo de escritura en su enlace público de lectura.
Se revocó el enlace de prueba y se retiró el archivo subido.

La configuración de administrador pasó `just check` y una prueba local de copiar,
renombrar y borrar. Un enlace de lectura rechazó esas tres operaciones con 403.

La imagen carga automáticamente los archivos `.conf` montados en `/cfg`. No
añadas esos mismos archivos mediante argumentos `-c`, porque duplicarías los
volúmenes. La unidad que instala la guía conserva su estado después de terminar
para permitir reinicios del contenedor.
