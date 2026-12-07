# Trabajar en nixi

Lee el [README](README.md) para ver dónde se configuran los módulos y los secretos. Cualquier cambio público debe poder evaluarse con `nix flake check --no-build` desde un clon sin acceso a `nixi-private`.

Usa datos ficticios en las pruebas y ejemplos. Guarda las definiciones de secretos y el inventario real en la configuración privada. Trata los cambios de despliegue como tareas del repo privado.
