import Foundation
import SwiftData
import SwiftUI

enum ContributionKind: String, CaseIterable, Identifiable, Hashable {
    case recipe
    case place
    case drink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recipe: return "Recetas"
        case .place: return "Lugares"
        case .drink: return "Bebidas"
        }
    }

    var symbol: String {
        switch self {
        case .recipe: return "fork.knife"
        case .place: return "map.fill"
        case .drink: return "cup.and.saucer.fill"
        }
    }

    var description: String {
        switch self {
        case .recipe: return "Platillos, ingredientes e historias que pasan de una generación a otra."
        case .place: return "Pueblos, paisajes y espacios culturales que vale la pena conocer."
        case .drink: return "Bebidas tradicionales, aguas frescas y sabores de cada región."
        }
    }
}

struct CulturalEntry: Identifiable {
    let id: String
    let kind: ContributionKind
    let title: String
    let region: String
    let description: String

    static let examples: [CulturalEntry] = [
        .init(id: "mole-poblano", kind: .recipe, title: "Mole poblano", region: "Puebla", description: "Salsa de chiles, especias y semillas que acompaña platillos de celebración."),
        .init(id: "cochinita-pibil", kind: .recipe, title: "Cochinita pibil", region: "Yucatán", description: "Cerdo adobado con achiote y cocinado lentamente, con variantes familiares."),
        .init(id: "enchiladas-potosinas", kind: .recipe, title: "Enchiladas potosinas", region: "San Luis Potosí", description: "Tortillas de masa enchilada, rellenas de queso y servidas con salsa."),
        .init(id: "oaxaca", kind: .place, title: "Oaxaca de Juárez", region: "Oaxaca", description: "Mercados, barrios, artesanía y cocina regional en los Valles Centrales."),
        .init(id: "sierra-gorda", kind: .place, title: "Sierra Gorda", region: "Querétaro", description: "Montañas, caminos serranos y misiones históricas rodeadas de naturaleza."),
        .init(id: "bacalar", kind: .place, title: "Bacalar", region: "Quintana Roo", description: "Un pueblo junto a una laguna de agua dulce y paisajes del Caribe mexicano."),
        .init(id: "agua-jamaica", kind: .drink, title: "Agua de jamaica", region: "En todo México", description: "Infusión de flor de jamaica, agua y azúcar al gusto."),
        .init(id: "chocolate-agua", kind: .drink, title: "Chocolate de agua", region: "Oaxaca", description: "Chocolate preparado con agua y batido hasta formar espuma."),
        .init(id: "pozol", kind: .drink, title: "Pozol", region: "Tabasco y Chiapas", description: "Bebida de maíz y cacao con distintas preparaciones locales.")
    ]
}

@Model
final class CommunityContribution {
    var kindRawValue: String
    var title: String
    var region: String
    var details: String
    var createdAt: Date

    var kind: ContributionKind {
        get { ContributionKind(rawValue: kindRawValue) ?? .recipe }
        set { kindRawValue = newValue.rawValue }
    }

    init(kind: ContributionKind, title: String, region: String, details: String) {
        kindRawValue = kind.rawValue
        self.title = title
        self.region = region
        self.details = details
        createdAt = .now
    }
}

enum AppColors {
    static let chile = Color(red: 0.62, green: 0.17, blue: 0.12)
    static let crema = Color(red: 0.98, green: 0.96, blue: 0.91)
    static let verde = Color(red: 0.16, green: 0.38, blue: 0.28)
}
