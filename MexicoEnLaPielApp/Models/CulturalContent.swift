import Foundation
import MapKit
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

    var singularTitle: String {
        switch self {
        case .recipe: return "receta"
        case .place: return "lugar"
        case .drink: return "bebida"
        }
    }

    var symbol: String {
        switch self {
        case .recipe: return "fork.knife"
        case .place: return "mappin.and.ellipse"
        case .drink: return "cup.and.saucer.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .recipe: return AppColors.chile
        case .place: return AppColors.verde
        case .drink: return Color(red: 0.68, green: 0.42, blue: 0.16)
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
    let municipality: String
    let author: String
    let details: String
    let latitude: Double?
    let longitude: Double?
    let imageName: String?

    static let examples: [CulturalEntry] = [
        .init(id: "mole-poblano", kind: .recipe, title: "Mole poblano", region: "Puebla", municipality: "Puebla", author: "Cocina de mi tierra", details: "Salsa de chiles, especias y semillas que acompaña platillos de celebración. Cada familia guarda su propia mezcla.", latitude: 19.0414, longitude: -98.2063, imageName: "RecipeCover"),
        .init(id: "cochinita-pibil", kind: .recipe, title: "Cochinita pibil", region: "Yucatán", municipality: "Mérida", author: "Sabores yucatecos", details: "Cerdo adobado con achiote y cocinado lentamente. Se suele acompañar con cebolla morada.", latitude: 20.9674, longitude: -89.5926, imageName: nil),
        .init(id: "oaxaca", kind: .place, title: "Mercados de Oaxaca", region: "Oaxaca", municipality: "Oaxaca de Juárez", author: "Rutas de Oaxaca", details: "Un recorrido por mercados, cocinas y oficios que cuentan historias de los Valles Centrales.", latitude: 17.0732, longitude: -96.7266, imageName: "PlaceCover"),
        .init(id: "bacalar", kind: .place, title: "Bacalar", region: "Quintana Roo", municipality: "Bacalar", author: "México por descubrir", details: "Un pueblo junto a una laguna de agua dulce, con paisajes y experiencias de la región.", latitude: 18.6783, longitude: -88.3953, imageName: nil),
        .init(id: "agua-jamaica", kind: .drink, title: "Agua de jamaica", region: "Veracruz", municipality: "Xalapa", author: "Recetas de familia", details: "Infusión de flor de jamaica, agua y azúcar al gusto. Una bebida presente en muchas mesas mexicanas.", latitude: 19.5438, longitude: -96.9102, imageName: "DrinkCover"),
        .init(id: "chocolate-agua", kind: .drink, title: "Chocolate de agua", region: "Oaxaca", municipality: "Oaxaca de Juárez", author: "Sabores de Oaxaca", details: "Chocolate preparado con agua y batido hasta formar espuma, compartido en reuniones y celebraciones.", latitude: 17.0732, longitude: -96.7266, imageName: nil)
    ]
}

@Model
final class CommunityContribution {
    var kindRawValue: String
    var title: String
    var region: String
    var details: String
    var createdAt: Date
    var municipality: String?
    var authorName: String?
    var latitude: Double?
    var longitude: Double?
    var photoData: Data?

    var kind: ContributionKind {
        get { ContributionKind(rawValue: kindRawValue) ?? .recipe }
        set { kindRawValue = newValue.rawValue }
    }

    init(
        kind: ContributionKind,
        title: String,
        region: String,
        details: String,
        municipality: String? = nil,
        authorName: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        photoData: Data? = nil
    ) {
        kindRawValue = kind.rawValue
        self.title = title
        self.region = region
        self.details = details
        self.municipality = municipality
        self.authorName = authorName
        self.latitude = latitude
        self.longitude = longitude
        self.photoData = photoData
        createdAt = .now
    }
}

struct FeedPost: Identifiable {
    let id: String
    let kind: ContributionKind
    let title: String
    let region: String
    let municipality: String
    let author: String
    let details: String
    let latitude: Double?
    let longitude: Double?
    let photoData: Data?
    let imageName: String?

    init(entry: CulturalEntry) {
        id = entry.id
        kind = entry.kind
        title = entry.title
        region = entry.region
        municipality = entry.municipality
        author = entry.author
        details = entry.details
        latitude = entry.latitude
        longitude = entry.longitude
        photoData = nil
        imageName = entry.imageName
    }

    init(contribution: CommunityContribution) {
        id = "local-\(contribution.persistentModelID)"
        kind = contribution.kind
        title = contribution.title
        region = contribution.region
        municipality = contribution.municipality ?? ""
        author = contribution.authorName?.isEmpty == false ? contribution.authorName! : "Colaborador"
        details = contribution.details
        latitude = contribution.latitude
        longitude = contribution.longitude
        photoData = contribution.photoData
        imageName = nil
    }

    var location: String {
        [municipality, region].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum AppColors {
    static let chile = Color(red: 0.61, green: 0.36, blue: 0.29)
    static let crema = Color(red: 0.95, green: 0.96, blue: 0.95)
    static let verde = Color(red: 0.09, green: 0.16, blue: 0.13)
    static let tinta = Color(red: 0.10, green: 0.12, blue: 0.11)
    static let linea = Color(red: 0.86, green: 0.88, blue: 0.86)
    static let oro = Color(red: 0.70, green: 0.59, blue: 0.38)
}
