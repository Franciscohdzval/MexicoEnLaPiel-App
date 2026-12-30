# México en la Piel

Aplicación iOS en SwiftUI para descubrir y compartir platillos, bebidas y destinos turísticos mexicanos. Incluye un servicio comunitario de referencia en Python y SQLite.

## Probar en el simulador

Desde la raíz del repositorio, con Python 3 instalado

~~~sh
python3 -m venv .venv
source .venv/bin/activate
pip install -r backend/requirements.txt
python -m backend.server
~~~

Deja esa terminal abierta. Abre `MexicoEnLaPielApp.xcodeproj` en Xcode, selecciona un simulador iPhone y pulsa Run con la configuración Debug. El simulador usa `http://127.0.0.1:8080` por defecto. En Perfil puedes crear dos cuentas sucesivamente para comprobar publicaciones, comentarios y favoritos. Las publicaciones nuevas esperan aprobación.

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
