# Trabajar en nixi-private

Lee el [README](README.md) para preparar cambios de Hoth, Scarif y el Mac. Los módulos reutilizables se editan en [nixi](https://github.com/danibram/nixi). Actualiza su revisión en `flake.lock` después de evaluar los perfiles que los importan.

Usa los nombres de los secretos, las rutas y los estados de los servicios para verificar cambios. Mantén los valores descifrados fuera de las salidas de herramientas, los diffs y los mensajes. Comprueba los destinatarios de cada `.age` antes de añadirlo.

Confirma que el remoto de este checkout apunta al repo privado antes de subir archivos de despliegue o secretos cifrados.
