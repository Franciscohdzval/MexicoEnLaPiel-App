import SwiftUI

private enum CultureTab: Hashable {
    case home
    case recipes
    case places
    case drinks
    case community
}

private enum ContributionKind: String, CaseIterable, Codable, Identifiable {
    case recipe
    case place
    case drink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recipe: "Recetas"
        case .place: "Lugares"
        case .drink: "Bebidas"
        }
    }

    var singularTitle: String {
        switch self {
        case .recipe: "receta"
        case .place: "lugar"
        case .drink: "bebida"
        }
    }

    var symbol: String {
        switch self {
        case .recipe: "fork.knife"
        case .place: "map.fill"
        case .drink: "cup.and.saucer.fill"
        }
    }

    var description: String {
        switch self {
        case .recipe: "Platillos, ingredientes e historias que pasan de una generación a otra."
        case .place: "Pueblos, paisajes y espacios culturales que vale la pena conocer."
        case .drink: "Bebidas tradicionales, aguas frescas y sabores de cada región."
        }
    }
}

private struct CulturalEntry: Identifiable {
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

private struct CommunityContribution: Identifiable, Codable {
    let id: UUID
    let kind: ContributionKind
    let title: String
    let region: String
    let description: String
    let createdAt: Date

    init(kind: ContributionKind, title: String, region: String, description: String) {
        id = UUID()
        self.kind = kind
        self.title = title
        self.region = region
        self.description = description
        createdAt = .now
    }

    private static let storageKey = "mexico-en-la-piel.contributions.v1"

    static func load() -> [CommunityContribution] {
        guard
            let data = UserDefaults.standard.data(forKey: storageKey),
            let saved = try? JSONDecoder().decode([CommunityContribution].self, from: data)
        else {
            return []
        }
        return saved
    }

    static func save(_ contributions: [CommunityContribution]) {
        guard let data = try? JSONEncoder().encode(contributions) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

private enum AppColors {
    static let chile = Color(red: 0.62, green: 0.17, blue: 0.12)
    static let crema = Color(red: 0.98, green: 0.96, blue: 0.91)
    static let verde = Color(red: 0.16, green: 0.38, blue: 0.28)
}

struct ContentView: View {
    @State private var selectedTab: CultureTab = .home
    @State private var showingContributionForm = false
    @State private var contributions = CommunityContribution.load()

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeScreen(
                onSelect: { selectedTab = $0 },
                onAdd: { showingContributionForm = true }
            )
            .tabItem { Label("Inicio", systemImage: "house.fill") }
            .tag(CultureTab.home)

            CatalogScreen(kind: .recipe)
                .tabItem { Label("Recetas", systemImage: "fork.knife") }
                .tag(CultureTab.recipes)

            CatalogScreen(kind: .place)
                .tabItem { Label("Lugares", systemImage: "map.fill") }
                .tag(CultureTab.places)

            CatalogScreen(kind: .drink)
                .tabItem { Label("Bebidas", systemImage: "cup.and.saucer.fill") }
                .tag(CultureTab.drinks)

            CommunityScreen(
                contributions: contributions,
                onAdd: { showingContributionForm = true }
            )
            .tabItem { Label("Comunidad", systemImage: "person.3.fill") }
            .tag(CultureTab.community)
        }
        .tint(AppColors.chile)
        .sheet(isPresented: $showingContributionForm) {
            ContributionForm { contribution in
                contributions.insert(contribution, at: 0)
                CommunityContribution.save(contributions)
            }
        }
    }
}

private struct HomeScreen: View {
    let onSelect: (CultureTab) -> Void
    let onAdd: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 10) {
                        Image(systemName: "sun.max.fill")
                            .font(.title2)
                            .foregroundStyle(AppColors.chile)
                        Text("MÉXICO EN LA PIEL")
                            .font(.subheadline.weight(.bold))
                            .tracking(2.2)
                            .foregroundStyle(AppColors.verde)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("La cultura se comparte.")
                            .font(.system(size: 36, weight: .bold, design: .serif))
                            .foregroundStyle(AppColors.verde)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Descubre recetas, lugares y bebidas de México. Comparte lo que sabes para mantener vivas nuestras tradiciones.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Explora México")
                            .font(.title3.bold())
                            .foregroundStyle(AppColors.verde)

                        categoryButton(.recipe, tab: .recipes)
                        categoryButton(.place, tab: .places)
                        categoryButton(.drink, tab: .drinks)
                    }

                    Button(action: onAdd) {
                        Label("Comparte una receta o recomienda un lugar", systemImage: "plus.circle.fill")
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(.white)
                            .padding(18)
                            .background(AppColors.chile, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)

                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(AppColors.chile)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("La memoria vive en comunidad")
                                .font(.headline)
                                .foregroundStyle(AppColors.verde)
                            Text("Cada receta y recomendación cuenta una historia.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColors.crema, in: RoundedRectangle(cornerRadius: 18))
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color.white)
            .navigationTitle("Inicio")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func categoryButton(_ kind: ContributionKind, tab: CultureTab) -> some View {
        Button {
            onSelect(tab)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: kind.symbol)
                    .font(.title3)
                    .foregroundStyle(AppColors.chile)
                    .frame(width: 42, height: 42)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.title)
                        .font(.headline)
                        .foregroundStyle(AppColors.verde)
                    Text(kind.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(AppColors.chile)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.crema, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

private struct CatalogScreen: View {
    let kind: ContributionKind

    private var entries: [CulturalEntry] {
        CulturalEntry.examples.filter { $0.kind == kind }
    }

    var body: some View {
        NavigationStack {
            List(entries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    Label(entry.region, systemImage: "mappin.and.ellipse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColors.chile)
                    Text(entry.title)
                        .font(.headline)
                        .foregroundStyle(AppColors.verde)
                    Text(entry.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                .listRowBackground(AppColors.crema.opacity(0.65))
            }
            .scrollContentBackground(.hidden)
            .background(Color.white)
            .navigationTitle(kind.title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Image(systemName: kind.symbol)
                        .foregroundStyle(AppColors.chile)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

private struct CommunityScreen: View {
    let contributions: [CommunityContribution]
    let onAdd: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if contributions.isEmpty {
                    ContentUnavailableView {
                        Label("Tu voz también cuenta", systemImage: "person.3.fill")
                    } description: {
                        Text("Comparte una receta, una bebida o un lugar especial para comenzar a reunir historias de México.")
                    } actions: {
                        Button("Hacer mi primer aporte", action: onAdd)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List(contributions) { contribution in
                        VStack(alignment: .leading, spacing: 8) {
                            Label(contribution.kind.title, systemImage: contribution.kind.symbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.chile)
                            Text(contribution.title)
                                .font(.headline)
                                .foregroundStyle(AppColors.verde)
                            if !contribution.region.isEmpty {
                                Text(contribution.region)
                                    .font(.subheadline.weight(.medium))
                            }
                            Text(contribution.description)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 7)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Comunidad")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onAdd) {
                        Label("Aportar", systemImage: "plus")
                    }
                }
            }
        }
    }
}

private struct ContributionForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ContributionKind = .recipe
    @State private var title = ""
    @State private var region = ""
    @State private var description = ""

    let onSave: (CommunityContribution) -> Void

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tu aporte") {
                    Picker("Tipo", selection: $kind) {
                        ForEach(ContributionKind.allCases) { option in
                            Label(option.title, systemImage: option.symbol)
                                .tag(option)
                        }
                    }
                    TextField("Nombre", text: $title)
                        .textInputAutocapitalization(.words)
                    TextField("Estado o región", text: $region)
                        .textInputAutocapitalization(.words)
                    TextField("Historia, recomendación o preparación", text: $description, axis: .vertical)
                        .lineLimit(4...8)
                }

                Section {
                    Text("Este prototipo guarda tus aportes en este dispositivo. Para compartirlos con otras personas, conectaremos un servicio en línea.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Comparte cultura")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let contribution = CommunityContribution(
                            kind: kind,
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            region: region.trimmingCharacters(in: .whitespacesAndNewlines),
                            description: description.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        onSave(contribution)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
