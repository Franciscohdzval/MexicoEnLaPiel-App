import Foundation
import MapKit
import SwiftData
import SwiftUI
import UIKit
import Vision

enum ContributionKind: String, CaseIterable, Identifiable, Hashable {
    case recipe
    case place
    case drink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recipe: return "Platillos"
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
        case .place: return AppColors.jade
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
    var tags: [String] = []
    var additionalLocations: [CulturalPlace] = []
    var publishedAt: Date? = nil

    static let examples: [CulturalEntry] = [
        .init(id: "mole-poblano", kind: .recipe, title: "Mole poblano", region: "Puebla", municipality: "Puebla", author: "Cocina de mi tierra", details: "Salsa de chiles, especias y semillas que acompaña platillos de celebración. Cada familia guarda su propia mezcla.", latitude: 19.0414, longitude: -98.2063, imageName: "RecipeCover", tags: ["Con chile", "Con carne"], additionalLocations: [CulturalPlace(id: "mole-poblano-oaxaca", municipality: "Oaxaca de Juárez", region: "Oaxaca", latitude: 17.0732, longitude: -96.7266)]),
        .init(id: "cochinita-pibil", kind: .recipe, title: "Cochinita pibil", region: "Yucatán", municipality: "Mérida", author: "Sabores yucatecos", details: "Cerdo adobado con achiote y cocinado lentamente. Se suele acompañar con cebolla morada.", latitude: 20.9674, longitude: -89.5926, imageName: nil, tags: ["Con chile", "Con carne"]),
        .init(id: "oaxaca", kind: .place, title: "Mercados de Oaxaca", region: "Oaxaca", municipality: "Oaxaca de Juárez", author: "Rutas de Oaxaca", details: "Un recorrido por mercados, cocinas y oficios que cuentan historias de los Valles Centrales.", latitude: 17.0732, longitude: -96.7266, imageName: "PlaceCover"),
        .init(id: "bacalar", kind: .place, title: "Bacalar", region: "Quintana Roo", municipality: "Bacalar", author: "México por descubrir", details: "Un pueblo junto a una laguna de agua dulce, con paisajes y experiencias de la región.", latitude: 18.6783, longitude: -88.3953, imageName: nil),
        .init(id: "agua-jamaica", kind: .drink, title: "Agua de jamaica", region: "Veracruz", municipality: "Xalapa", author: "Recetas de familia", details: "Infusión de flor de jamaica, agua y azúcar al gusto. Una bebida presente en muchas mesas mexicanas.", latitude: 19.5438, longitude: -96.9102, imageName: "DrinkCover", tags: ["Sin alcohol", "Agua fresca"]),
        .init(id: "chocolate-agua", kind: .drink, title: "Chocolate de agua", region: "Oaxaca", municipality: "Oaxaca de Juárez", author: "Sabores de Oaxaca", details: "Chocolate preparado con agua y batido hasta formar espuma, compartido en reuniones y celebraciones.", latitude: 17.0732, longitude: -96.7266, imageName: nil, tags: ["Sin alcohol", "Caliente"])
    ]
}

struct CulturalPlace: Identifiable, Hashable, Codable {
    let id: String
    let municipality: String
    let region: String
    let latitude: Double
    let longitude: Double

    var displayName: String {
        [municipality, region].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum DestinationSearch {
    static func matchesText(_ query: String, in value: String) -> Bool {
        let queryTokens = normalize(query).split(whereSeparator: \.isWhitespace).map(String.init)
        let normalizedValue = normalize(value)
        guard !queryTokens.isEmpty, queryTokens.allSatisfy({ $0.count >= 2 }) else { return false }
        return queryTokens.allSatisfy { normalizedValue.contains($0) }
    }

    static func matches(_ query: String, in destination: String) -> Bool {
        let queryTokens = normalize(query).split(whereSeparator: \.isWhitespace).map(String.init)
        let destinationText = normalize(destination)
        let destinationWords = destinationText.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !queryTokens.isEmpty, queryTokens.allSatisfy({ $0.count >= 2 }) else { return false }
        return queryTokens.allSatisfy { token in
            destinationText.contains(token) || destinationWords.contains { word in
                token.count >= 5 && editDistanceAtMostOne(token, word)
            }
        }
    }

    static func score(_ query: String, in destination: String) -> Int {
        let normalizedQuery = normalize(query)
        let normalizedDestination = normalize(destination)
        if normalizedDestination == normalizedQuery { return 100 }
        if normalizedDestination.hasPrefix(normalizedQuery) { return 80 }
        if normalizedDestination.contains(normalizedQuery) { return 60 }
        return 40
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func editDistanceAtMostOne(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs)
        let right = Array(rhs)
        guard abs(left.count - right.count) <= 1 else { return false }
        var leftIndex = 0
        var rightIndex = 0
        var differences = 0
        while leftIndex < left.count && rightIndex < right.count {
            if left[leftIndex] == right[rightIndex] {
                leftIndex += 1
                rightIndex += 1
            } else {
                differences += 1
                guard differences <= 1 else { return false }
                if left.count > right.count {
                    leftIndex += 1
                } else if right.count > left.count {
                    rightIndex += 1
                } else {
                    leftIndex += 1
                    rightIndex += 1
                }
            }
        }
        if leftIndex < left.count || rightIndex < right.count { differences += 1 }
        return differences <= 1
    }
}

enum ContributionModeration {
    private static let prohibitedTerms: Set<String> = [
        "puta", "puto", "putas", "putos", "mierda", "pendejo", "pendeja", "pendejos", "pendejas",
        "cabron", "cabrona", "chingar", "chingada", "chingado", "verga", "joder", "maricon",
        "putain", "merde", "connard", "connasse", "salope", "fuck", "fucking", "shit", "bitch", "asshole"
    ]
    private static let sensitiveImageLabels = ["nudity", "nude", "pornography", "pornographic", "erotic", "explicit", "sexual activity", "gore", "graphic violence"]

    static func textIssue(in fields: [String]) -> String? {
        for field in fields where containsProhibitedLanguage(field) {
            return "No se puede publicar: el texto contiene lenguaje ofensivo. Edita el texto y vuelve a intentarlo."
        }
        return nil
    }

    static func imageIssue(in data: Data) -> String? {
        do {
            let classification = VNClassifyImageRequest()
            let textRecognition = VNRecognizeTextRequest()
            textRecognition.recognitionLevel = .accurate
            textRecognition.usesLanguageCorrection = false
            try VNImageRequestHandler(data: data).perform([classification, textRecognition])

            let hasSensitiveImage = (classification.results ?? []).contains { observation in
                observation.confidence >= 0.18 && sensitiveImageLabels.contains { observation.identifier.localizedCaseInsensitiveContains($0) }
            }
            if hasSensitiveImage {
                return "No se puede publicar esta foto porque el análisis detectó contenido sensible. Elige otra imagen."
            }

            let recognizedText = (textRecognition.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
            if containsProhibitedLanguage(recognizedText) {
                return "No se puede publicar esta foto porque contiene texto ofensivo. Elige otra imagen."
            }
            return nil
        } catch {
            return "No pudimos analizar la foto. Elige otra imagen e inténtalo de nuevo."
        }
    }

    private static func containsProhibitedLanguage(_ text: String) -> Bool {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "0", with: "o")
            .replacingOccurrences(of: "1", with: "i")
            .replacingOccurrences(of: "3", with: "e")
            .replacingOccurrences(of: "4", with: "a")
            .replacingOccurrences(of: "5", with: "s")
            .replacingOccurrences(of: "7", with: "t")
        let tokens = folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return tokens.contains { prohibitedTerms.contains($0) }
    }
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
    var tagsRawValue: String?
    var ownerID: String?
    var additionalLocationsData: Data?
    var nationwideFlag: Bool?

    var tags: [String] {
        (tagsRawValue ?? "").split(separator: "|").map(String.init)
    }

    var additionalLocations: [CulturalPlace] {
        get { (try? JSONDecoder().decode([CulturalPlace].self, from: additionalLocationsData ?? Data())) ?? [] }
        set { additionalLocationsData = try? JSONEncoder().encode(newValue) }
    }

    var isNationwide: Bool { nationwideFlag ?? false }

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
        photoData: Data? = nil,
        tags: [String] = [],
        ownerID: String? = nil,
        additionalLocations: [CulturalPlace] = [],
        isNationwide: Bool = false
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
        tagsRawValue = tags.joined(separator: "|")
        self.ownerID = ownerID
        additionalLocationsData = try? JSONEncoder().encode(kind == .place ? [] : additionalLocations)
        nationwideFlag = kind == .place ? false : isNationwide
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
    let tags: [String]
    let mapLocations: [CulturalPlace]
    let ownerID: String?
    let isNationwide: Bool
    let publishedAt: Date?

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
        tags = entry.tags
        ownerID = nil
        isNationwide = false
        publishedAt = entry.publishedAt
        var entryLocations = entry.additionalLocations
        if let latitude = entry.latitude, let longitude = entry.longitude {
            entryLocations.insert(CulturalPlace(id: "\(entry.id)-primary", municipality: entry.municipality, region: entry.region, latitude: latitude, longitude: longitude), at: 0)
        }
        if entry.kind == .place {
            entryLocations = Array(entryLocations.prefix(1))
        }
        mapLocations = entryLocations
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
        tags = contribution.tags
        ownerID = contribution.ownerID
        publishedAt = contribution.createdAt
        isNationwide = contribution.kind == .place ? false : contribution.isNationwide
        if isNationwide {
            mapLocations = [CulturalPlace(id: "\(id)-nationwide", municipality: "Todo México", region: "", latitude: 23.6345, longitude: -102.5528)]
        } else if let latitude = contribution.latitude, let longitude = contribution.longitude {
            let primary = CulturalPlace(id: "\(id)-primary", municipality: contribution.municipality ?? "", region: contribution.region, latitude: latitude, longitude: longitude)
            mapLocations = [primary] + (contribution.kind == .place ? [] : contribution.additionalLocations)
        } else {
            mapLocations = []
        }
    }

    var location: String {
        [municipality, region].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func matchesDestination(_ query: String) -> Bool {
        if isNationwide { return true }
        let queryTerms = Self.normalized(query).split(whereSeparator: \.isWhitespace)
        guard !queryTerms.isEmpty else { return true }
        let locations = mapLocations.map(\.displayName) + [location]
        return locations.contains { value in
            let searchableLocation = Self.normalized(value)
            return queryTerms.allSatisfy { searchableLocation.contains($0) }
        }
    }

    func matchesSmartFilter(_ filter: String) -> Bool {
        tags.contains { $0.localizedCaseInsensitiveCompare(filter) == .orderedSame }
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum AppColors {
    static let chile = adaptive(light: (0.65, 0.32, 0.23), dark: (0.82, 0.43, 0.32))
    static let crema = adaptive(light: (0.961, 0.953, 0.937), dark: (0.063, 0.067, 0.078))
    static let superficie = adaptive(light: (1.0, 0.996, 0.984), dark: (0.110, 0.114, 0.133))
    static let superficieElevada = adaptive(light: (0.98, 0.972, 0.953), dark: (0.145, 0.149, 0.173))
    // Shared accent colors retain the existing names used throughout the views.
    static let verde = adaptive(light: (0.46, 0.16, 0.26), dark: (0.86, 0.52, 0.63))
    static let verdeFondo = adaptive(light: (0.43, 0.14, 0.24), dark: (0.43, 0.17, 0.27))
    static let jade = adaptive(light: (0.20, 0.46, 0.37), dark: (0.36, 0.65, 0.54))
    static let tinta = adaptive(light: (0.10, 0.11, 0.13), dark: (0.96, 0.95, 0.93))
    static let linea = adaptive(light: (0.85, 0.84, 0.82), dark: (0.22, 0.23, 0.26))
    static let oro = adaptive(light: (0.49, 0.37, 0.33), dark: (0.75, 0.64, 0.60))
    static let halo = adaptive(light: (0.79, 0.61, 0.65), dark: (0.34, 0.13, 0.21))

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

struct PremiumPageBackground: View {
    var body: some View {
        ZStack {
            AppColors.crema
            RadialGradient(
                colors: [AppColors.halo.opacity(0.16), .clear],
                center: .topTrailing,
                startRadius: 8,
                endRadius: 430
            )
            RadialGradient(
                colors: [AppColors.oro.opacity(0.055), .clear],
                center: .bottomLeading,
                startRadius: 4,
                endRadius: 340
            )
        }
        .ignoresSafeArea()
    }
}


// Original line icons for the cultural categories.
struct CulturalCategoryIcon: View {
    let kind: ContributionKind
    var size: CGFloat = 20

    private var drawing: Path {
        Path { path in
            switch kind {
            case .recipe:
                // A folded tortilla with a curved shell and visible filling.
                path.move(to: CGPoint(x: 2.5, y: 17))
                path.addQuadCurve(to: CGPoint(x: 21.5, y: 17), control: CGPoint(x: 12, y: 2))
                path.addQuadCurve(to: CGPoint(x: 2.5, y: 17), control: CGPoint(x: 12, y: 22))
                path.move(to: CGPoint(x: 4, y: 14))
                path.addLine(to: CGPoint(x: 5.5, y: 10.5))
                path.addLine(to: CGPoint(x: 8, y: 11))
                path.addLine(to: CGPoint(x: 10, y: 7.5))
                path.addLine(to: CGPoint(x: 12.5, y: 9))
                path.addLine(to: CGPoint(x: 15, y: 7.5))
                path.addLine(to: CGPoint(x: 18.5, y: 11))
                path.addLine(to: CGPoint(x: 20, y: 13))
                path.move(to: CGPoint(x: 7, y: 16.3))
                path.addQuadCurve(to: CGPoint(x: 17.5, y: 15), control: CGPoint(x: 12, y: 11.5))
            case .place:
                // Stepped architecture and the central stairway.
                path.move(to: CGPoint(x: 2, y: 21))
                path.addLine(to: CGPoint(x: 22, y: 21))
                path.move(to: CGPoint(x: 3, y: 20))
                path.addLine(to: CGPoint(x: 3, y: 17))
                path.addLine(to: CGPoint(x: 6, y: 17))
                path.addLine(to: CGPoint(x: 6, y: 13.5))
                path.addLine(to: CGPoint(x: 9, y: 13.5))
                path.addLine(to: CGPoint(x: 9, y: 10))
                path.addLine(to: CGPoint(x: 15, y: 10))
                path.addLine(to: CGPoint(x: 15, y: 13.5))
                path.addLine(to: CGPoint(x: 18, y: 13.5))
                path.addLine(to: CGPoint(x: 18, y: 17))
                path.addLine(to: CGPoint(x: 21, y: 17))
                path.addLine(to: CGPoint(x: 21, y: 20))
                path.addRect(CGRect(x: 9.5, y: 5, width: 5, height: 5))
                path.move(to: CGPoint(x: 10, y: 20))
                path.addLine(to: CGPoint(x: 11, y: 11))
                path.move(to: CGPoint(x: 14, y: 20))
                path.addLine(to: CGPoint(x: 13, y: 11))
                for y in [14.0, 17.0] {
                    path.move(to: CGPoint(x: 10.7, y: y))
                    path.addLine(to: CGPoint(x: 13.3, y: y))
                }
            case .drink:
                // A steaming cup of chocolate with a handle and saucer.
                path.addEllipse(in: CGRect(x: 4, y: 10, width: 14, height: 3.5))
                path.move(to: CGPoint(x: 4, y: 11.8))
                path.addQuadCurve(to: CGPoint(x: 8, y: 19), control: CGPoint(x: 4.5, y: 17.5))
                path.addQuadCurve(to: CGPoint(x: 14, y: 19), control: CGPoint(x: 11, y: 20))
                path.addQuadCurve(to: CGPoint(x: 18, y: 11.8), control: CGPoint(x: 17.5, y: 17.5))
                path.move(to: CGPoint(x: 18, y: 12.5))
                path.addCurve(to: CGPoint(x: 16.5, y: 17),
                              control1: CGPoint(x: 23, y: 11), control2: CGPoint(x: 22, y: 17))
                path.move(to: CGPoint(x: 3, y: 21))
                path.addQuadCurve(to: CGPoint(x: 19, y: 21), control: CGPoint(x: 11, y: 23))
                for x in [8.0, 12.0, 16.0] {
                    path.move(to: CGPoint(x: x, y: 8.5))
                    path.addCurve(to: CGPoint(x: x, y: 3),
                                  control1: CGPoint(x: x - 2, y: 6.5), control2: CGPoint(x: x + 2, y: 5))
                }
            }
        }
    }

    var body: some View {
        Canvas { context, bounds in
            let scale = min(bounds.width, bounds.height) / 24
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            context.stroke(drawing.applying(transform), with: .foreground,
                           style: StrokeStyle(lineWidth: 1.5 * scale, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}


// Native interactive glass on supported systems, with a solid fallback on iOS 17–25.
extension View {
    @ViewBuilder
    func culturalControlGlass(selected: Bool) -> some View {
        if #available(iOS 26.0, *) {
            if selected {
                glassEffect(.regular.tint(AppColors.verdeFondo).interactive(), in: .capsule)
            } else {
                glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            background(selected ? AppColors.verdeFondo : AppColors.superficie, in: Capsule())
                .overlay(Capsule().stroke(selected ? .clear : AppColors.linea.opacity(0.7), lineWidth: 1))
        }
    }

    @ViewBuilder
    func culturalGlassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent).tint(AppColors.verdeFondo)
            } else {
                buttonStyle(.glass)
            }
        } else {
            if prominent {
                buttonStyle(.borderedProminent).tint(AppColors.verdeFondo)
            } else {
                buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    func culturalNavigationGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
