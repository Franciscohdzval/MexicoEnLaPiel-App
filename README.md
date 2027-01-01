# México en la Piel

Aplicación iOS en SwiftUI para descubrir y compartir platillos, bebidas y destinos turísticos mexicanos. Incluye un servicio comunitario en Python con PostgreSQL en Alwaysdata y SQLite para desarrollo local.

## Primera versión beta con Alwaysdata

La primera beta comunitaria está conectada a [México en la Piel en Alwaysdata](https://mexicoenlapiel.alwaysdata.net/health). El servicio HTTPS utiliza PostgreSQL para cuentas, publicaciones e interacciones compartidas. Las publicaciones nuevas pasan por revisión antes de aparecer para toda la comunidad.

En una compilación Debug para iPhone, la dirección de Alwaysdata está configurada por defecto. En Perfil → Cuenta comunitaria puedes comprobar la conexión. Los moderadores autorizados acceden a Perfil → ⚙️ → Administración → Revisar publicaciones. La cuenta de moderación inicial es `@fhzv`.

La beta requiere conexión a internet para las funciones comunitarias. La recuperación por correo necesita configurar SMTP. Antes de un lanzamiento comercial, revisa las condiciones del plan de alojamiento y la [guía de lanzamiento](docs/production-readiness.md).

Consulta [la configuración de Alwaysdata](docs/alwaysdata.md) y [la guía de moderación](docs/moderation.md).

## Catálogo regional editorial

El catálogo incluido reúne platillos de las 32 entidades federativas y bebidas de distintas regiones. Cada entrada incluye una nota cultural, una preparación breve y etiquetas de búsqueda. Las asociaciones regionales son orientativas y pueden incluir varios estados. Los puntos representan áreas de referencia y no restaurantes ni disponibilidad verificada.

Los comentarios de ejemplo se identifican como ficticios y no cuentan como opiniones o valoraciones reales. Las fotografías disponibles son de referencia, con autor, enlace y licencia visibles en el detalle. Las entradas sin una fotografía verificada muestran la ilustración de categoría.

El catálogo se reconstruye con [scripts/build-regional-catalog.py](scripts/build-regional-catalog.py). Las entradas adicionales con fuentes y sus créditos se conservan desde el JSON del backend. El JSON de [backend](backend/regional_catalog.json) se copia al recurso de Xcode al ejecutar el script. Las fotografías revisadas y sus créditos se conservan al regenerar. Para comprobar la cobertura y la sincronización ejecuta `python -m unittest backend.test_regional_catalog`.

Para activar los nuevos identificadores en la comunidad, despliega también `backend/regional_catalog.json` junto con los archivos del backend y reinicia el sitio WSGI. La inicialización añade los identificadores sin eliminar publicaciones existentes.

Para actualizar una instalación existente en Alwaysdata, ejecuta desde la raíz del proyecto
`bash scripts/update-alwaysdata-catalog.sh mexicoenlapiel SHA256:FINGERPRINT`.
Sustituye la huella por la ED25519 que aparece en Acceso remoto → SSH/SFTP. El script crea un respaldo y solicita la contraseña SSH en tu terminal. Reinicia después el sitio WSGI desde el panel. Comprueba que `/health` indique `"catalog_revision": "guest-oaxaca-trust-v1"`.

Las asociaciones y preparaciones son resúmenes editoriales orientativos. Entre las referencias generales se encuentran [Sabores de México de Profeco](https://promotores.profeco.gob.mx/pdf/2021/08/PRESEN_Sabores_Mexico_PD%208.21.pdf) y el [Sistema de Información Cultural](https://sic.gob.mx/). Las recetas familiares pueden variar.

## Probar en el simulador

Desde la raíz del repositorio, con Python 3 instalado

~~~sh
bash scripts/start-community-dev.sh
~~~

Deja esa terminal abierta. El script prepara el entorno e inicia el servicio local. Abre `MexicoEnLaPielApp.xcodeproj` en Xcode, selecciona un simulador iPhone y pulsa Run con la configuración Debug. En Perfil → Cuenta comunitaria verás el estado de conexión. La dirección predeterminada es Alwaysdata, también en el simulador. Para usar el servicio local, cambia la dirección a http://localhost:8080 en Cuenta comunitaria (Debug). Cambiar de servidor cierra la sesión actual. Las publicaciones nuevas esperan aprobación.

En otra terminal, desde la raíz y con el mismo entorno virtual

~~~sh
python -m backend.admin queue
python -m backend.admin show ID --image-out /tmp/revision.jpg
python -m backend.admin approve ID
~~~

Desliza Inicio hacia abajo para ver la publicación aprobada. Sustituye ID por el identificador de la cola. Para un iPhone físico se necesita una dirección HTTPS accesible desde el teléfono. Debug permite configurarla en Perfil → Cuenta comunitaria.

## Verificación

~~~sh
python -m unittest backend.test_server -v
xcodebuild -project MexicoEnLaPielApp.xcodeproj -scheme MexicoEnLaPielApp -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
~~~

## Nivel cultural del perfil

El perfil usa un nivel cultural de diez etapas y muestra dos componentes. Una experiencia personal con nota, una opinión pública aprobada o un aporte original confirmado cuenta una sola vez por elemento. Probarlo en varias ubicaciones no multiplica los puntos.

Cada experiencia suma 1 punto. Un elemento original aprobado y confirmado por su autor suma 4 puntos adicionales, para un total de 5 si aún no se había registrado. Las fotos y comentarios adicionales sobre elementos existentes no reciben el bono. Las publicaciones pendientes o rechazadas no reciben el bono. Los autores pueden confirmar su experiencia en el detalle de publicaciones antiguas.

Los umbrales de los niveles son 0, 5, 12, 22, 35, 52, 74, 102, 137 y 180 puntos. El porcentaje de exploración del catálogo se mantiene separado y puede cambiar al crecer el catálogo. Las notas privadas se guardan en el diario de la cuenta y se incluyen en el nivel del dispositivo; las contribuciones y opiniones públicas se consultan mediante `/v1/me/level` con sesión iniciada. El backend debe actualizarse junto con la app para que funcionen la confirmación y el cálculo de aportes.

## Preparación sin costes

Consulta la [lista de lanzamiento sin costes](docs/free-launch-checklist.md) y ejecuta el verificador local de Release antes de distribuir una versión.

## Antes de publicar

Consulta [la guía de lanzamiento y monetización](docs/production-readiness.md). Incluye despliegue, moderación, patrocinios, privacidad y límites conocidos. La beta de Alwaysdata está alojada por separado de la app.

For the detailed tourist and community journey review, release blockers and proposed rollout, see the [launch audit](docs/launch-audit.md).

## Backend deployment

See [Oracle Free Tier and Render migration](docs/oracle-render.md).

### Shared experiences on existing entries

Open a dish or drink and choose **Compartir una experiencia** to add up to four photos, a rating, a note, or a mapped location. Each submission is reviewed separately. Approved locations appear on the existing entry's map, and approved photos and notes appear in its community gallery. Tourist places retain one fixed location.

The moderator can review these submissions under **Perfil → Cuenta → Administración → Revisar experiencias y fotos**. Deploy the updated backend files and restart the WSGI site before testing against Alwaysdata. The existing startup schema initialization creates the new table without removing existing data.

### Acceso a la comunidad

La app solicita iniciar sesión o crear una cuenta antes de mostrar el contenido. La API exige una sesión válida para consultar y publicar contenido comunitario. Si la sesión caduca, se solicita iniciar sesión de nuevo. Si el servidor no está disponible, la app ofrece reintentar la verificación.

### Avatares de perfil

En **Perfil → Editar perfil**, el usuario puede elegir uno de seis retratos de animales mexicanos en estilo 3D ilustrado (mapache, guajolote, águila, tlacuache, coyote y ajolote) o seleccionar una foto de su fototeca. Las fotos se convierten a JPEG y quedan pendientes hasta que un moderador las apruebe en **Perfil → Cuenta → Administración → Revisar fotos de perfil**. Mientras tanto, la comunidad sigue viendo el avatar anterior.

Para probarlo con Alwaysdata, despliega los archivos de backend actualizados y reinicia el sitio WSGI. La inicialización crea la tabla de avatares sin borrar las cuentas existentes.
