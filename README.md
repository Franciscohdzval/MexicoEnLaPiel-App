# México en la Piel

Aplicación iOS en SwiftUI para descubrir y compartir platillos, bebidas y destinos turísticos mexicanos. Incluye un servicio comunitario de referencia en Python y SQLite.

## Probar en el simulador

Desde la raíz del repositorio, con Python 3 instalado

~~~sh
bash scripts/start-community-dev.sh
~~~

Deja esa terminal abierta. El script prepara el entorno e inicia el servicio local. Abre `MexicoEnLaPielApp.xcodeproj` en Xcode, selecciona un simulador iPhone y pulsa Run con la configuración Debug. En Perfil → Cuenta comunitaria verás el estado de conexión. En un iPhone físico se necesita una dirección HTTPS accesible desde el teléfono. Debug permite configurarla en Cuenta comunitaria. Las publicaciones nuevas esperan aprobación.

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

## Antes de publicar

Consulta [la guía de lanzamiento y monetización](docs/production-readiness.md). Incluye despliegue, moderación, patrocinios, privacidad y límites conocidos. El servicio no está alojado automáticamente al instalar la app.

## Backend deployment

See [Oracle Free Tier and Render migration](docs/oracle-render.md).
