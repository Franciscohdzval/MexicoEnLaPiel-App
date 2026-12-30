# Moderación desde Perfil

La API concede permisos por ID interno de usuario. El nombre de usuario solo se utiliza para localizar la cuenta durante la activación por el operador. Cambiar el nombre no concede permisos. La API verifica la sesión y el permiso en cada operación.

## Actualización en Alwaysdata

Desde la raíz del proyecto ejecuta:

```bash
bash scripts/update-alwaysdata-moderation.sh mexicoenlapiel SHA256:FINGERPRINT
```

Sustituye la huella por la huella ED25519 que muestra Alwaysdata en el panel de acceso SSH. El script comprueba la huella y guarda una copia de los archivos anteriores. Reinicia el sitio WSGI desde el panel de Alwaysdata después de actualizar.

## Cuenta de moderación

El seudónimo de la cuenta inicial es `@fhzv`. El permiso se asignó a su ID interno en Alwaysdata. Si cambias el seudónimo, el permiso se conserva en esa misma cuenta.

El usuario SSH de Alwaysdata es `mexicoenlapiel` y la base de datos es `mexicoenlapiel_community`. Las contraseñas se guardan por separado y nunca deben añadirse al repositorio.

## Activar tu cuenta una sola vez

Conéctate por SSH a tu cuenta de Alwaysdata y ejecuta desde el servidor:

```bash
cd ~/mexico-app
.venv/bin/python -m backend.alwaysdata_moderator --account mexicoenlapiel --database mexicoenlapiel_community fhzv
```

Comprueba que el correo mostrado corresponda a tu cuenta antes de escribir CONFIRMAR. Introduce la contraseña de PostgreSQL solo en la terminal. Ajusta el seudónimo si tu cuenta tiene otro. Para retirar permisos, usa backend.admin revoke-moderator con la conexión PostgreSQL configurada por el operador.

Abre Perfil → engrane → Revisar publicaciones. La sección aparece tras conectar y verificar los permisos. Abre una historia, revisa su foto y texto y aprueba o rechaza. Solo las aprobadas pasan a la comunidad.
