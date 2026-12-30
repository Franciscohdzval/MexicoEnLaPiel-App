# Guía de lanzamiento de México en la Piel

## Qué funciona y qué falta

La app iOS incluye catálogo editorial inicial, búsqueda, mapa, perfiles, registro de experiencias, favoritos y avisos cercanos opcionales. El servicio comunitario añade cuentas, sesiones, publicaciones con foto obligatoria, comentarios, Me gusta, seguimiento, bloqueo, denuncias y eliminación de publicaciones o cuenta. Los aportes nuevos quedan pendientes hasta que un operador los aprueba. Las experiencias y los guardados se sincronizan con la cuenta al modificarse y se combinan con los datos locales al iniciar sesión.

El catálogo inicial es ilustrativo. Sus coordenadas de platillos y bebidas representan zonas de referencia y no garantizan disponibilidad en un establecimiento. Verifica nombres, imágenes, derechos y ubicaciones con fuentes locales antes del lanzamiento. Los aportes antiguos guardados en SwiftData siguen siendo privados en el dispositivo y se deben volver a enviar para su revisión. Los avatares locales y los perfiles compartidos como archivos no se sincronizan con el servidor.

Este servicio es una base para una beta pequeña. SQLite, imágenes en la base de datos, límites de 300 publicaciones y directorio de 100 perfiles por consulta requieren una migración antes de crecer. No hay facturación automática, panel web de administración, verificación de correo al registrarse ni moderación automática de imágenes. La recuperación de contraseña requiere SMTP configurado. No se ha desplegado ningún servidor ni creado una cuenta comercial.

## Despliegue de una beta

Construye la imagen desde la raíz

~~~sh
docker build -f backend/Dockerfile -t mexico-community .
docker run --name mexico-community -p 127.0.0.1:8080:8080 -v mexico-data:/data mexico-community
~~~

Configura un dominio y un proxy HTTPS delante del servicio. El contenedor solo escucha en el puerto local indicado. Usa un volumen persistente, restringe el acceso al operador y configura monitorización de /health, registros sin tokens, alertas, copias de seguridad y restauraciones probadas. Para SQLite usa su mecanismo de backup con la base activa. No copies únicamente el archivo principal mientras WAL está activo. Mantén una sola instancia de escritura y configura correctamente la IP de cliente en el proxy antes de confiar en límites por dirección.

En los Build Settings del target iOS configura los valores de Release

- MEXICO_API_BASE_URL con la URL HTTPS del servicio.
- MEXICO_SUPPORT_EMAIL con un correo de soporte atendido.
- MEXICO_PRIVACY_URL y MEXICO_TERMS_URL con páginas públicas HTTPS revisadas.

No incluyas secretos en Xcode ni en Git. Para recuperar contraseñas configura en el servidor MEXICO_SMTP_HOST, MEXICO_SMTP_PORT (587 por defecto), MEXICO_MAIL_FROM y, si el proveedor los requiere, MEXICO_SMTP_USER y MEXICO_SMTP_PASSWORD. El envío utiliza STARTTLS. Verifica entrega y dominio de correo antes de abrir registros.

Prueba dos cuentas en dispositivos distintos con HTTPS. Comprueba permisos de ubicación, publicación y aprobación, fotos, búsqueda por región, comentarios, denuncias, bloqueo, cierre de sesión, eliminación de cuenta y recuperación de contraseña. El servicio de desarrollo de Python solo sirve para pruebas locales.

## Moderación diaria

Los filtros de texto detectan parte del lenguaje ofensivo en español, francés e inglés. No sustituyen la revisión humana. La foto se decodifica y vuelve a codificar como JPEG, sin metadatos originales. Un operador debe revisar el contenido visual y cultural antes de aprobarlo. Verifica que el lugar sea turístico, que la ubicación sea correcta y que el autor tenga derechos sobre la foto.

En una instalación local

~~~sh
python -m backend.admin queue
python -m backend.admin show ID --image-out /tmp/revision.jpg
python -m backend.admin approve ID
python -m backend.admin reject ID
python -m backend.admin reports
python -m backend.admin remove-comment ID
~~~

En Docker ejecuta los mismos comandos con `docker exec mexico-community python -m backend.admin ...`. Los comandos operan sobre la misma base persistente. Elimina las copias temporales de fotos tras revisarlas. Una publicación rechazada sigue visible para su autor. Para retirar una publicada, el operador puede rechazarla. Define responsables, horarios de revisión, criterios de apelación y un procedimiento de atención a denuncias antes de aceptar usuarios reales.

## Modelo de ingresos inicial

La primera opción implementada es un patrocinio identificado de lugares turísticos reales. Un negocio contrata una campaña mediante un acuerdo comercial externo con alcance, duración, precio y condiciones claros. El operador verifica la identidad del negocio, consentimiento, URL y publicación aprobada. Después activa la etiqueta visible y el enlace del lugar

~~~sh
python -m backend.admin sponsor ID --url https://sitio-del-lugar.example
python -m backend.admin unsponsor ID
~~~

Solo se permiten publicaciones de lugares físicos aprobados de usuarios. Los ejemplos editoriales iniciales no admiten patrocinio. El patrocinio no modifica el orden de los Me gusta ni las puntuaciones. Desactiva cada campaña al terminar el contrato. La herramienta no cobra ni factura. Gestiona contratos, facturación e impuestos con asesoría local.

Empieza con entrevistas a restaurantes, mercados y operadores turísticos. Prueba cinco campañas pequeñas y mide visitas al enlace, renovaciones y coste de moderación. La app aún no mide clics de patrocinio. Si se incorporan métricas, informa al usuario y evita recoger ubicación precisa sin necesidad. Un ejemplo hipotético de cinco campañas de MXN 1,000 al mes produce MXN 5,000 brutos antes de alojamiento, soporte, ventas e impuestos. No es una previsión de ingresos.

Otra opción futura es una suscripción de funciones digitales mediante StoreKit, con restauración de compras y gestión de derechos en servidor. No está implementada. Mantén el descubrimiento básico gratuito durante la validación. Evita cobrar por mejores valoraciones.

## Requisitos para el lanzamiento público

- Publicar políticas reales de privacidad y uso, explicar retención, ubicación y moderación, y habilitar soporte atendido. Revisar obligaciones legales con un profesional local.
- Incorporar verificación de correo, protección contra abuso distribuido, recuperación y observabilidad operativa. Probar restauraciones y rotación de secretos.
- Mantener la eliminación de cuenta dentro de la app y definir el tratamiento de denuncias y copias de seguridad. Revisar el acceso a datos privados y las políticas de retención.
- Evaluar las reglas de Apple sobre contenido generado por usuarios, privacidad y compras digitales. Preparar una cuenta de revisión y comprobar el flujo completo en hardware real.
- Añadir paginación, almacenamiento de objetos y una base de datos administrada al crecer. Medir latencia y coste por foto.
- Ampliar el catálogo validado para que los porcentajes de descubrimiento representen el catálogo disponible. Las alertas cercanas dependen de permisos de iOS y ubicaciones conocidas.

Referencias de Apple

- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [Account deletion](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/)
- [StoreKit](https://developer.apple.com/documentation/storekit/in-app-purchase)
