# MexicoEnLaPiel-App

Aplicación para iPhone construida con SwiftUI para descubrir y compartir la cultura mexicana.

## Arquitectura actual

- `MexicoEnLaPielApp.swift`: punto de entrada y contenedor SwiftData.
- `ContentView.swift`: navegación por Inicio, Recetas, Lugares, Bebidas y Comunidad.
- `Models/CulturalContent.swift`: categorías, contenido de ejemplo, colores y modelo local de contribución.
- `Assets.xcassets`: catálogo de recursos visuales.

Las contribuciones se guardan localmente con SwiftData. Todavía no se sincronizan entre dispositivos ni usuarios. No hay cuentas, moderación ni pagos.

## Abrir el proyecto

1. Abre `MexicoEnLaPielApp.xcodeproj` en Xcode.
2. Elige un simulador iPhone con iOS 17 o posterior.
3. Ejecuta con **Run**.
