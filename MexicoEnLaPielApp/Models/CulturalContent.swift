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

// Shared keywords keep the contribution form, feed and map filters consistent.
struct CulturalKeyword: Identifiable, Hashable {
    let title: String
    let symbol: String
    var id: String { title }

    static let food: [Self] = [
        .init(title: "Picante", symbol: "flame"),
        .init(title: "Con carne", symbol: "fork.knife"),
        .init(title: "Puerco", symbol: "pawprint"),
        .init(title: "Res", symbol: "fork.knife"),
        .init(title: "Pollo", symbol: "bird"),
        .init(title: "Pescado", symbol: "fish"),
        .init(title: "Mariscos", symbol: "water.waves"),
        .init(title: "Vegetariano", symbol: "leaf"),
        .init(title: "Vegano", symbol: "leaf.circle"),
        .init(title: "Dulce", symbol: "sparkles"),
        .init(title: "Postre", symbol: "birthday.cake"),
        .init(title: "Maíz", symbol: "circle.grid.3x3"),
        .init(title: "Sin chile", symbol: "sun.max"),
        .init(title: "Tradicional", symbol: "book.closed")
    ]
    static let drinks: [Self] = [
        .init(title: "Con alcohol", symbol: "wineglass"),
        .init(title: "Sin alcohol", symbol: "drop"),
        .init(title: "Agua fresca", symbol: "water.waves"),
        .init(title: "Caliente", symbol: "cup.and.saucer"),
        .init(title: "Fría", symbol: "snowflake"),
        .init(title: "Dulce", symbol: "sparkles"),
        .init(title: "Ácida", symbol: "circle.lefthalf.filled"),
        .init(title: "Agave", symbol: "leaf"),
        .init(title: "Cacao", symbol: "cup.and.heat.waves"),
        .init(title: "Vegano", symbol: "leaf.circle"),
        .init(title: "Tradicional", symbol: "book.closed")
    ]
    static let places: [Self] = [
        .init(title: "Cultural", symbol: "building.columns"),
        .init(title: "Histórico", symbol: "clock"),
        .init(title: "Naturaleza", symbol: "leaf"),
        .init(title: "Gastronómico", symbol: "fork.knife"),
        .init(title: "Arqueológico", symbol: "mountain.2"),
        .init(title: "Museo", symbol: "building.columns.fill"),
        .init(title: "Aire libre", symbol: "sun.max"),
        .init(title: "Arquitectura", symbol: "building.2"),
        .init(title: "Mercado", symbol: "basket"),
        .init(title: "Tradicional", symbol: "book.closed")
    ]

    static func choices(for kind: ContributionKind) -> [Self] {
        switch kind {
        case .recipe: return food
        case .drink: return drinks
        case .place: return places
        }
    }

    static func canonical(_ title: String) -> String {
        title.compare("Con chile", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame ? "Picante" : title
    }

    static func symbol(for title: String) -> String {
        (food + drinks + places).first {
            $0.title.compare(canonical(title), options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }?.symbol ?? "tag"
    }

    // Fill older posts only from explicit words in their descriptions.
    static func displayTags(_ tags: [String], kind: ContributionKind, title: String, details: String) -> [String] {
        var result: [String] = []
        func append(_ value: String) {
            let value = canonical(value)
            if !result.contains(where: { $0.localizedCaseInsensitiveCompare(value) == .orderedSame }) {
                result.append(value)
            }
        }
        tags.forEach(append)
        guard result.count < 3 else { return result }
        let text = (title + " " + details).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
        let phrases: [String: [String]]
        switch kind {
        case .recipe:
            phrases = ["Picante": ["picante", "con chile", "chiles"], "Con carne": ["carne", "cerdo", "puerco", "pollo", "res"],
                       "Puerco": ["cerdo", "puerco", "cochinita"], "Pollo": ["pollo"], "Pescado": ["pescado"],
                       "Mariscos": ["mariscos", "camarón"], "Vegetariano": ["vegetariano", "vegetariana"],
                       "Dulce": ["dulce"], "Postre": ["postre"], "Maíz": ["maíz"], "Sin chile": ["sin chile"]]
        case .drink:
            phrases = ["Con alcohol": ["con alcohol"], "Sin alcohol": ["sin alcohol"], "Agua fresca": ["agua fresca"],
                       "Caliente": ["caliente"], "Fría": ["fría"], "Dulce": ["dulce"], "Agave": ["agave"],
                       "Cacao": ["cacao", "chocolate"]]
        case .place:
            phrases = ["Cultural": ["cultural", "culturales"], "Histórico": ["histórico", "histórica"],
                       "Naturaleza": ["naturaleza", "laguna"], "Mercado": ["mercado", "mercados"],
                       "Gastronómico": ["gastronómico", "cocinas"], "Museo": ["museo"],
                       "Arqueológico": ["arqueológico"], "Arquitectura": ["arquitectura"]]
        }
        for choice in choices(for: kind) where result.count < 3 {
            guard let words = phrases[choice.title] else { continue }
            let found = words.contains { word in
                let normalized = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
                let pattern = #"(?<![a-z0-9])"# + NSRegularExpression.escapedPattern(for: normalized) + #"(?![a-z0-9])"#
                return text.range(of: pattern, options: .regularExpression) != nil
            }
            if found { append(choice.title) }
        }
        return result
    }
}

struct CulturalKeywordLabel: View {
    let title: String

    var body: some View {
        Label(title, systemImage: CulturalKeyword.symbol(for: title))
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppColors.tinta.opacity(0.82))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(AppColors.superficieElevada, in: Capsule())
    }
}

// Broad geographic coverage for dishes and drinks. Map markers represent regions.
enum MexicoMacroregion: String, CaseIterable, Identifiable {
    case north, center, south
    var id: String { rawValue }
    var title: String {
        switch self {
        case .north: return "Norte"
        case .center: return "Centro"
        case .south: return "Sur"
        }
    }
    var states: [String] {
        switch self {
        case .north:
            return ["Baja California", "Baja California Sur", "Chihuahua", "Coahuila", "Durango", "Nuevo León", "Sinaloa", "Sonora", "Tamaulipas", "Zacatecas"]
        case .center:
            return ["Aguascalientes", "Ciudad de México", "Colima", "Estado de México", "Guanajuato", "Hidalgo", "Jalisco", "Michoacán", "Morelos", "Nayarit", "Puebla", "Querétaro", "San Luis Potosí", "Tlaxcala"]
        case .south:
            return ["Campeche", "Chiapas", "Guerrero", "Oaxaca", "Quintana Roo", "Tabasco", "Veracruz", "Yucatán"]
        }
    }
    var coordinate: CLLocationCoordinate2D {
        switch self {
        case .north: return .init(latitude: 28.63, longitude: -106.07)
        case .center: return .init(latitude: 19.43, longitude: -99.13)
        case .south: return .init(latitude: 17.07, longitude: -96.72)
        }
    }
    func matches(_ query: String) -> Bool {
        let q = MexicanStates.normalized(query)
        guard !q.isEmpty else { return true }
        return MexicanStates.normalized(title + " de México").contains(q) ||
            states.contains {
                let state = MexicanStates.normalized($0)
                return state.contains(q) || q.hasPrefix(state + " ") || q.hasPrefix(state + ",")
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
    var preparation: String? = nil
    let latitude: Double?
    let longitude: Double?
    let imageName: String?
    var tags: [String] = []
    var additionalLocations: [CulturalPlace] = []
    var publishedAt: Date? = nil
    var isRegional: Bool = false
    var sampleComments: [CatalogSampleComment] = []
    var photoCredit: CatalogPhotoCredit? = nil
    var samplePhoto: CatalogSamplePhoto? = nil

    static let examples: [CulturalEntry] = {
        let places: [CulturalEntry] = [
            .init(id: "oaxaca", kind: .place, title: "Mercados de Oaxaca", region: "Oaxaca", municipality: "Oaxaca de Juárez", author: "Rutas de Oaxaca", details: "Un recorrido por mercados, cocinas y oficios que cuentan historias de los Valles Centrales.", latitude: 17.0732, longitude: -96.7266, imageName: "PlaceCover", tags: ["Mercado", "Cultural", "Gastronómico"]),
            .init(id: "bacalar", kind: .place, title: "Bacalar", region: "Quintana Roo", municipality: "Bacalar", author: "México por descubrir", details: "Un pueblo junto a una laguna de agua dulce, con paisajes y experiencias de la región.", latitude: 18.6783, longitude: -88.3953, imageName: "BacalarCover", tags: ["Naturaleza", "Aire libre", "Tradicional"])
        ]
        guard let data = NSDataAsset(name: "RegionalCatalog")?.data,
              let catalog = try? JSONDecoder().decode([RegionalCatalogEntry].self, from: data) else { return places }
        let entries = catalog.compactMap { $0.entry }
        return entries + places
    }()

}

struct CatalogSampleComment: Codable, Identifiable {
    let author: String
    let location: String
    let message: String
    var id: String { author + "|" + location }
}

struct CatalogPhotoCredit: Codable {
    let source: String
    let author: String
    let license: String
    let licenseURL: String
    let title: String
    let changes: String
}

struct CatalogSamplePhoto: Codable {
    let imageName: String
    let credit: CatalogPhotoCredit
}

private struct RegionalCatalogEntry: Decodable {
    struct Region: Decodable {
        let region: String
        let latitude: Double
        let longitude: Double
    }
    let id: String
    let kind: String
    let title: String
    let regions: [Region]
    let tags: [String]
    let details: String
    let preparation: String
    let sampleComments: [CatalogSampleComment]
    let imageName: String?
    let photoCredit: CatalogPhotoCredit?
    let samplePhoto: CatalogSamplePhoto?

    var entry: CulturalEntry? {
        guard let kind = ContributionKind(rawValue: kind), let first = regions.first else { return nil }
        let locations = regions.enumerated().map { index, region in
            CulturalPlace(id: "\(id)-regional-\(index)", municipality: "Cobertura aproximada",
                          region: region.region, latitude: region.latitude, longitude: region.longitude)
        }
        return CulturalEntry(id: id, kind: kind, title: title, region: first.region, municipality: "",
                             author: "México en la Piel", details: details, preparation: preparation,
                             latitude: nil, longitude: nil, imageName: imageName, tags: tags,
                             additionalLocations: locations, isRegional: true,
                             sampleComments: sampleComments, photoCredit: photoCredit, samplePhoto: samplePhoto)
    }
}

struct CulturalPlace: Identifiable, Hashable, Codable {
    let id: String
    let municipality: String
    let region: String
    let latitude: Double
    let longitude: Double

    var displayName: String {
        if municipality == "Cobertura aproximada" { return region }
        return [municipality, region].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var isApproximateCoverage: Bool {
        region == "Zona aproximada" || id.hasSuffix("-nationwide") || municipality == "Cobertura aproximada"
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
    // Match whole words, including common inflections and simple character substitutions.
    private static let prohibitedTerms: Set<String> = [
        "puta", "putas", "puto", "putos", "putita", "putito", "putazo", "putazos",
        "mierda", "mierdas", "mierdero", "pendejo", "pendeja", "pendejos", "pendejas",
        "pendejada", "pendejadas", "cabron", "cabrona", "cabrones", "cabronas",
        "chingar", "chingas", "chingada", "chingado", "chingados", "chingadas", "chinguen",
        "chingate", "chingadera", "chingaderas", "verga", "vergas", "joder", "jodete",
        "coño", "culero", "culera", "culeros", "culeras", "culo", "culos", "ojete", "ojetes",
        "pinche", "pinches", "mamona", "mamones", "mamon", "mamadas", "mamado", "porno", "pornografia", "pornografico", "pornografica",
        "maricon", "maricones", "zorra", "zorras", "imbecil", "imbeciles", "estupido", "estupida",
        "estupidos", "estupidas", "idiota", "idiotas", "perra", "perras",
        "putain", "merde", "connard", "connasse", "salope", "encule",
        "fuck", "fucking", "fucker", "shit", "shitty", "bitch", "bitches", "asshole", "cunt"
    ]
    private static let languagePattern: NSRegularExpression? = {
        let terms = prohibitedTerms.map {
            $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        }.sorted { $0.count > $1.count }
        let alternatives = terms.map { term in
            term.map { character in
                NSRegularExpression.escapedPattern(for: String(character)) + "{1,3}"
            }.joined(separator: #"[\p{Z}\p{P}\p{S}_]*"#)
        }.joined(separator: "|")
        return try? NSRegularExpression(pattern: "(?<![a-z0-9])(?:" + alternatives + ")(?![a-z0-9])")
    }()
    private static let sensitiveImageLabels = ["nudity", "nude", "pornography", "pornographic", "erotic", "explicit", "sexual activity", "gore", "graphic violence"]

    static func textIssue(in fields: [String]) -> String? {
        for field in fields where containsProhibitedLanguage(field) {
            return "El texto contiene lenguaje ofensivo u obsceno. Edítalo antes de continuar."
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
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
        let visible = String(folded.unicodeScalars.filter { $0.properties.generalCategory != .format })
        let normalized = visible
            .replacingOccurrences(of: "0", with: "o")
            .replacingOccurrences(of: "1", with: "i")
            .replacingOccurrences(of: "3", with: "e")
            .replacingOccurrences(of: "4", with: "a")
            .replacingOccurrences(of: "5", with: "s")
            .replacingOccurrences(of: "7", with: "t")
            .replacingOccurrences(of: "@", with: "a")
            .replacingOccurrences(of: "$", with: "s")
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        return languagePattern?.firstMatch(in: normalized, range: range) != nil
    }

}

struct ModerationNotice: View {
    let fields: [String]

    var body: some View {
        if let issue = ContributionModeration.textIssue(in: fields) {
            Label(issue, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(AppColors.chile)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(issue)
        }
    }
}

@Model
final class CommunityContribution {
    var kindRawValue: String
    var title: String
    var region: String
    var details: String
    var preparation: String?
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
    var macroregionsRawValue: String?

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
        preparation: String? = nil,
        municipality: String? = nil,
        authorName: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        photoData: Data? = nil,
        tags: [String] = [],
        ownerID: String? = nil,
        additionalLocations: [CulturalPlace] = [],
        isNationwide: Bool = false,
        macroregions: [MexicoMacroregion] = []
    ) {
        kindRawValue = kind.rawValue
        self.title = title
        self.region = region
        self.details = details
        self.preparation = kind == .place ? nil : preparation
        self.municipality = municipality
        self.authorName = authorName
        self.latitude = latitude
        self.longitude = longitude
        self.photoData = photoData
        tagsRawValue = tags.joined(separator: "|")
        self.ownerID = ownerID
        additionalLocationsData = try? JSONEncoder().encode(kind == .place ? [] : additionalLocations)
        nationwideFlag = kind == .place ? false : isNationwide
        macroregionsRawValue = kind == .place ? nil : macroregions.map(\.rawValue).joined(separator: "|")
        createdAt = .now
    }
}

struct CulturalStorySections: View {
    let kind: ContributionKind
    let history: String
    let preparation: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if kind == .place {
                Text(history)
                    .font(.body).lineSpacing(3)
                    .foregroundStyle(AppColors.tinta)
            } else {
                section("Historia y recuerdos", symbol: "heart.text.clipboard", text: history)
                if let preparation, !preparation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    section("Preparación", symbol: "list.bullet", text: preparation)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section(_ title: String, symbol: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.headline.weight(.semibold))
                .foregroundStyle(AppColors.verde)
            Text(text)
                .font(.body).lineSpacing(3)
                .foregroundStyle(AppColors.tinta)
        }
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
    let preparation: String?
    let latitude: Double?
    let longitude: Double?
    let photoData: Data?
    let imageName: String?
    let tags: [String]
    var mapLocations: [CulturalPlace]
    let ownerID: String?
    let isNationwide: Bool
    let macroregions: [MexicoMacroregion]
    let publishedAt: Date?
    var publicationStatus = "published"
    var sponsored = false
    var sponsorURL: String? = nil
    var authorAvatarPreset: String? = nil
    var authorAvatarVersion: String? = nil
    var communityRating: CommunityRatingSummary? = nil
    var sampleComments: [CatalogSampleComment] = []
    var photoCredit: CatalogPhotoCredit? = nil
    var samplePhoto: CatalogSamplePhoto? = nil
    var isEditorialRegional: Bool = false

    func communityRating(at location: CulturalPlace) -> CommunityLocationRating? {
        guard let communityRating else { return nil }
        if kind == .place {
            return CommunityLocationRating(location: location, average: communityRating.average, count: communityRating.count)
        }
        let point = CLLocation(latitude: location.latitude, longitude: location.longitude)
        return communityRating.locations.filter {
            MexicanStates.normalized($0.location.region) == MexicanStates.normalized(location.region) &&
            point.distance(from: CLLocation(latitude: $0.location.latitude, longitude: $0.location.longitude)) <= 300
        }.max { $0.count < $1.count }
    }

    init(entry: CulturalEntry) {
        id = entry.id
        kind = entry.kind
        title = entry.title
        region = entry.region
        municipality = entry.municipality
        author = entry.author
        details = entry.details
        preparation = entry.preparation
        latitude = entry.latitude
        longitude = entry.longitude
        photoData = nil
        imageName = entry.imageName
        tags = CulturalKeyword.displayTags(entry.tags, kind: entry.kind, title: entry.title, details: entry.details)
        ownerID = nil
        isNationwide = false
        macroregions = []
        publishedAt = entry.publishedAt
        sampleComments = entry.sampleComments
        photoCredit = entry.photoCredit
        samplePhoto = entry.samplePhoto
        isEditorialRegional = entry.isRegional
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
        publicationStatus = "local"
        id = "local-\(contribution.persistentModelID)"
        kind = contribution.kind
        title = contribution.title
        region = contribution.region
        municipality = contribution.municipality ?? ""
        author = contribution.authorName?.isEmpty == false ? contribution.authorName! : "Colaborador"
        details = contribution.details
        preparation = contribution.preparation
        latitude = contribution.latitude
        longitude = contribution.longitude
        photoData = contribution.photoData
        imageName = nil
        tags = CulturalKeyword.displayTags(contribution.tags, kind: contribution.kind, title: contribution.title, details: contribution.details)
        ownerID = contribution.ownerID
        publishedAt = contribution.createdAt
        isNationwide = contribution.kind == .place ? false : contribution.isNationwide
        macroregions = contribution.kind == .place ? [] : (contribution.macroregionsRawValue ?? "")
            .split(separator: "|").compactMap { MexicoMacroregion(rawValue: String($0)) }
        if !macroregions.isEmpty {
            let postID = id
            mapLocations = macroregions.map { area in
                CulturalPlace(id: "\(postID)-region-\(area.rawValue)", municipality: area.title + " de México",
                              region: "Zona aproximada", latitude: area.coordinate.latitude, longitude: area.coordinate.longitude)
            }
        } else if isNationwide {
            mapLocations = [CulturalPlace(id: "\(id)-nationwide", municipality: "Todo México", region: "", latitude: 23.6345, longitude: -102.5528)]
        } else if let latitude = contribution.latitude, let longitude = contribution.longitude {
            let primary = CulturalPlace(id: "\(id)-primary", municipality: contribution.municipality ?? "", region: contribution.region, latitude: latitude, longitude: longitude)
            mapLocations = [primary] + (contribution.kind == .place ? [] : contribution.additionalLocations)
        } else {
            mapLocations = []
        }
    }

    var hasRegionalCoverage: Bool { !macroregions.isEmpty }
    var hasBroadCoverage: Bool { isNationwide || hasRegionalCoverage || isEditorialRegional }

    func matchesRegionLocation(_ query: String, location: CulturalPlace) -> Bool {
        guard hasRegionalCoverage else { return false }
        return macroregions.contains { area in
            location.id.hasSuffix("-region-" + area.rawValue) && area.matches(query)
        }
    }

    var coverageStates: [String] {
        if isNationwide { return MexicanStates.names }
        if isEditorialRegional { return mapLocations.map(\.region) }
        return macroregions.flatMap(\.states)
    }

    var location: String {
        [municipality, region].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func matchesDestination(_ query: String) -> Bool {
        if isNationwide { return true }
        if hasRegionalCoverage { return macroregions.contains { $0.matches(query) } }
        let queryTerms = Self.normalized(query).split(whereSeparator: \.isWhitespace)
        guard !queryTerms.isEmpty else { return true }
        let locations = mapLocations.map(\.displayName) + [location]
        return locations.contains { value in
            let searchableLocation = Self.normalized(value)
            return queryTerms.allSatisfy { searchableLocation.contains($0) }
        }
    }

    func matchesSmartFilter(_ filter: String) -> Bool {
        tags.contains { CulturalKeyword.canonical($0).localizedCaseInsensitiveCompare(CulturalKeyword.canonical(filter)) == .orderedSame }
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
                // Street taco viewed from above, with a soft corn tortilla.
                path.move(to: CGPoint(x: 2, y: 14))
                path.addCurve(to: CGPoint(x: 11, y: 5.5),
                              control1: CGPoint(x: 2, y: 10), control2: CGPoint(x: 6, y: 6.5))
                path.addCurve(to: CGPoint(x: 22, y: 11),
                              control1: CGPoint(x: 16, y: 4), control2: CGPoint(x: 21, y: 6.5))
                path.addCurve(to: CGPoint(x: 13, y: 19.5),
                              control1: CGPoint(x: 23, y: 15), control2: CGPoint(x: 18, y: 19))
                path.addCurve(to: CGPoint(x: 2, y: 14),
                              control1: CGPoint(x: 7, y: 21), control2: CGPoint(x: 2, y: 18))
                path.closeSubpath()
                path.move(to: CGPoint(x: 3.5, y: 17))
                path.addQuadCurve(to: CGPoint(x: 18.5, y: 18), control: CGPoint(x: 9, y: 23))
                // Chopped carne, onion and cilantro in the center.
                path.move(to: CGPoint(x: 6, y: 13))
                path.addLine(to: CGPoint(x: 9, y: 10.5))
                path.addLine(to: CGPoint(x: 12, y: 11.5))
                path.addLine(to: CGPoint(x: 15, y: 9))
                path.addLine(to: CGPoint(x: 18.5, y: 11.5))
                path.addLine(to: CGPoint(x: 16, y: 15))
                path.addLine(to: CGPoint(x: 11, y: 16.5))
                path.addLine(to: CGPoint(x: 6, y: 13))
                path.move(to: CGPoint(x: 10, y: 13))
                path.addLine(to: CGPoint(x: 12, y: 14))
                path.move(to: CGPoint(x: 14, y: 12))
                path.addLine(to: CGPoint(x: 15.5, y: 12.5))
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


// Use the custom taco where SF Symbols has no matching category symbol.
struct CulturalKindSymbol: View {
    let kind: ContributionKind
    var size: CGFloat = 18

    var body: some View {
        if kind == .recipe {
            CulturalCategoryIcon(kind: kind, size: size)
        } else {
            Image(systemName: kind.symbol)
                .font(.system(size: size, weight: .semibold))
        }
    }
}

// Enamel-style category illustrations inspired by Talavera, clay chocolate cups and stepped Mexican architecture.
struct CulturalCategoryIllustration: View {
    let kind: ContributionKind
    var size: CGFloat = 28

    private let ink = Color(red: 0.20, green: 0.15, blue: 0.19)
    private let cream = Color(red: 0.99, green: 0.89, blue: 0.71)
    private let gold = Color(red: 0.82, green: 0.57, blue: 0.38)
    private let glaze = Color(red: 0.56, green: 0.23, blue: 0.35)
    private let jade = Color(red: 0.36, green: 0.62, blue: 0.49)
    private let clay = Color(red: 0.65, green: 0.31, blue: 0.29)

    var body: some View {
        Canvas { context, bounds in
            var canvas = context
            let scale = min(bounds.width, bounds.height) / 32
            canvas.scaleBy(x: scale, y: scale)

            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
            }
            func fill(_ path: Path, _ color: Color) {
                canvas.fill(path, with: .color(color))
            }
            func shade(_ path: Path, _ light: Color, _ dark: Color) {
                canvas.fill(path, with: .linearGradient(Gradient(colors: [light, dark]),
                    startPoint: point(5, 3), endPoint: point(27, 29)))
            }
            func stroke(_ path: Path, _ color: Color, _ width: CGFloat = 1) {
                canvas.stroke(path, with: .color(color),
                    style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func polygon(_ points: [CGPoint]) -> Path {
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    for next in points.dropFirst() { p.addLine(to: next) }
                    p.closeSubpath()
                }
            }

            fill(ellipse(4, 27, 24, 3), ink.opacity(0.24))
            switch kind {
            case .recipe:
                // A street taco on a soft corn tortilla, seen from above.
                let tortilla = Path { p in
                    p.move(to: point(3, 19))
                    p.addCurve(to: point(15, 7), control1: point(3, 13), control2: point(9, 8))
                    p.addCurve(to: point(29, 13), control1: point(22, 5), control2: point(28, 8))
                    p.addCurve(to: point(18, 25), control1: point(31, 19), control2: point(24, 24))
                    p.addCurve(to: point(3, 19), control1: point(10, 28), control2: point(3, 24))
                    p.closeSubpath()
                }
                shade(tortilla, cream, gold)
                stroke(tortilla, ink.opacity(0.7), 1)
                let edge = Path { p in
                    p.move(to: point(5, 23))
                    p.addQuadCurve(to: point(26, 21), control: point(16, 31))
                }
                stroke(edge, clay.opacity(0.8), 0.9)
                let meat = Path { p in
                    p.move(to: point(7, 17))
                    p.addQuadCurve(to: point(16, 11), control: point(11, 12))
                    p.addQuadCurve(to: point(25, 14), control: point(22, 9))
                    p.addQuadCurve(to: point(17, 22), control: point(24, 20))
                    p.addQuadCurve(to: point(7, 17), control: point(11, 24))
                    p.closeSubpath()
                }
                shade(meat, clay, Color(red: 0.38, green: 0.20, blue: 0.14))
                for (x, y) in [(9.0, 16.0), (14, 14), (19, 16), (15, 19), (22, 13)] as [(CGFloat, CGFloat)] {
                    fill(ellipse(x, y, 2.4, 1.8), gold)
                }
                for (x, y) in [(11.0, 15.0), (17, 13), (20, 18), (12, 19)] as [(CGFloat, CGFloat)] {
                    fill(ellipse(x, y, 2.7, 1.7), jade)
                }
                for (x, y) in [(13.0, 16.0), (18, 18), (23, 15)] as [(CGFloat, CGFloat)] {
                    fill(ellipse(x, y, 1.7, 1.7), cream)
                }
            case .drink:
                // Glazed clay cup, chocolate foam and rising steam.
                let handle = ellipse(21, 14, 8, 9)
                stroke(handle, ink.opacity(0.7), 3.2)
                stroke(handle, gold, 1.7)
                let cup = Path { p in
                    p.move(to: point(5, 13))
                    p.addLine(to: point(8, 23))
                    p.addQuadCurve(to: point(22, 23), control: point(15, 30))
                    p.addLine(to: point(25, 13))
                    p.closeSubpath()
                }
                shade(cup, gold, clay)
                stroke(cup, ink.opacity(0.65), 0.9)
                let rim = ellipse(5, 10, 20, 6)
                shade(rim, cream, gold)
                stroke(rim, ink.opacity(0.7), 0.8)
                fill(ellipse(7, 11, 16, 3.6), Color(red: 0.40, green: 0.19, blue: 0.13))
                stroke(Path { p in
                    p.move(to: point(8, 19))
                    p.addQuadCurve(to: point(22, 19), control: point(15, 22))
                }, cream, 1.2)
                for x in [11.0, 15, 19] {
                    fill(polygon([point(x, 21), point(x + 1.1, 22.2), point(x, 23.3), point(x - 1.1, 22.2)]), cream)
                }
                for x in [12.0, 18] {
                    let steam = Path { p in
                        p.move(to: point(x, 9))
                        p.addCurve(to: point(x, 2), control1: point(x - 3, 6.5), control2: point(x + 3, 5))
                    }
                    stroke(steam, cream, 1.25)
                    stroke(steam, gold.opacity(0.85), 0.55)
                }
            case .place:
                // A stepped stone pyramid, central stairway and sun.
                shade(ellipse(22, 3, 6, 6), cream, gold)
                let temple = polygon([
                    point(3, 25), point(3, 22), point(6, 22), point(6, 18),
                    point(9, 18), point(9, 14), point(12, 14), point(12, 9),
                    point(19, 9), point(19, 14), point(22, 14), point(22, 18),
                    point(25, 18), point(25, 22), point(28, 22), point(28, 25)
                ])
                shade(temple, cream, gold)
                stroke(temple, ink.opacity(0.72), 0.95)
                let stair = polygon([point(12, 25), point(14, 13), point(17, 13), point(20, 25)])
                shade(stair, clay, Color(red: 0.49, green: 0.28, blue: 0.24))
                stroke(stair, ink.opacity(0.5), 0.65)
                for y in [16.0, 19, 22] {
                    stroke(Path { p in
                        p.move(to: point(13, y))
                        p.addLine(to: point(18.5, y))
                    }, cream.opacity(0.85), 0.75)
                }
                stroke(Path { p in
                    p.move(to: point(6, 21)); p.addLine(to: point(11, 21))
                    p.move(to: point(20, 17)); p.addLine(to: point(22, 17))
                }, clay.opacity(0.75), 0.8)
                fill(ellipse(2, 24, 5, 2.5), jade)
            }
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
