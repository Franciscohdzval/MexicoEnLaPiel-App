# MexicoEnLaPiel-App

Aplicación para iPhone construida con SwiftUI y MapKit para descubrir y compartir la cultura mexicana.

## Primera experiencia

- **Inicio**: feed visual con publicaciones de recetas, lugares y bebidas.
- **Mapa**: marcadores filtrables por categoría y selección de una publicación.
- **Aportar**: formulario con autor, estado, municipio e historia; los lugares pueden marcarse en el mapa.
- **Comunidad**: lista de aportes guardados en el dispositivo.

Las publicaciones y los botones de me gusta/guardar todavía son locales. No hay cuentas ni sincronización entre usuarios. La participación compartida y la moderación requieren el backend previsto para una fase posterior.

## Arquitectura

- `MexicoEnLaPielApp.swift`: punto de entrada y contenedor SwiftData.
- `ContentView.swift`: navegación y estado local.
- `Models/CulturalContent.swift`: categorías, publicaciones de ejemplo y modelo SwiftData.
- `Features/`: feed, mapa, formulario de aportes y comunidad.

## Abrir el proyecto

1. Abre `MexicoEnLaPielApp.xcodeproj` en Xcode.
2. Elige un simulador iPhone con iOS 17 o posterior.
3. Ejecuta con **Run**.
