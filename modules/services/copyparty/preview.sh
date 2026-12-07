#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ! -f "$1" ]]; then
  echo 'Usage: bash preview.sh /path/to/copyparty-sfx.py' >&2
  exit 1
fi

theme_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
preview_dir="$(mktemp -d "${TMPDIR:-/tmp}/copyparty-preview.XXXXXX")"
files="$preview_dir/files"
mkdir -p "$files/Vacaciones" "$files/Fotos 2025" "$files/Documentos/Facturas" "$files/Música" \
  "$preview_dir/state" "$preview_dir/theme"
cat "$theme_dir/theme/icons.css" "$theme_dir/theme/family.css" > "$preview_dir/theme/sensible-family.css"
cp "$theme_dir/theme/archivos.js" "$preview_dir/theme/archivos.js"
cp "$theme_dir/family-README.md" "$files/README.md"
printf 'Archivo de ejemplo para probar la descarga.\n' > "$files/Notas del viaje.txt"
printf 'Documentación de ejemplo.\n' > "$files/Vacaciones/Itinerario.txt"
# Placeholder files with realistic names and sizes.
python3 - "$files" <<'EOF'
import sys
root = sys.argv[1]
for name, size in [
    ("Fotos 2025/IMG_20250714_playa.jpg", 3_400_000),
    ("Fotos 2025/IMG_20250715_cena.jpg", 2_900_000),
    ("Fotos 2025/IMG_20250716_atardecer.heic", 1_800_000),
    ("Documentos/Contrato alquiler.pdf", 420_000),
    ("Documentos/Facturas/Factura luz octubre 2025.pdf", 180_000),
    ("Música/Canción de cumpleaños.mp3", 3_500_000),
    ("Vídeo boda Lucía y Pablo - versión larga final.mp4", 1_240_000_000),
    ("Copia de seguridad.zip", 800_000),
]:
    with open(f"{root}/{name}", "wb") as f:
        f.truncate(size)
EOF
printf 'Sample files and state: %s\n' "$preview_dir"
printf 'Admin: demo / demo-local\nRead-only: familia / familia-local\n'

XDG_CONFIG_HOME="$preview_dir/state" python3 "$1" \
  -i 127.0.0.1 -p 3929 --http-only --no-robots --no-thumb \
  --name 'Archivos' --lang spa --theme 3 --rcm yy --ui-filesz 7 \
  --usernames -a demo:demo-local -a familia:familia-local \
  --shr /s --shr-site http://127.0.0.1:3929/ \
  -e2d --hist "$preview_dir/state/history" \
  --html-head-s '<link rel="stylesheet" href="/.theme/sensible-family.css?ce">' \
  --js-browser /.theme/archivos.js \
  --ui-norepl --csp-ui "script-src 'nonce-{{ js_nonce }}'; worker-src 'self'" \
  -v "$files::A,demo:r,familia:c,noscript" \
  -v "$preview_dir/theme:/.theme:r"
