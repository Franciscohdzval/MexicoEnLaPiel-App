# Evitar elementos duplicados

Al escribir el nombre en Aportar, la app consulta publicaciones existentes antes de pedir la foto. Por ejemplo, “quesadillas de pollo” y “quesadillas con pollo” comparten una identidad normalizada. La app permite abrir la publicación existente para comentar o registrar una experiencia.

El servidor bloquea una segunda publicación con la misma identidad, incluso si se envía desde una versión anterior. Los platillos y bebidas se comparan por nombre normalizado. Los lugares se comparan por nombre, estado y municipio para permitir sitios homónimos en distintas ciudades.

Las coincidencias aproximadas son sugerencias. Los nombres con ingredientes distintivos pueden publicarse como elementos diferentes. La normalización cubre variaciones comunes de acentos, artículos y plurales, y puede omitir sinónimos. Los duplicados anteriores requieren revisión manual.

Para activar esta función en Alwaysdata hay que desplegar juntos `backend/server.py` y `backend/duplicates.py` y reiniciar el sitio WSGI. Los scripts de despliegue incluidos ya contemplan ambos archivos.
