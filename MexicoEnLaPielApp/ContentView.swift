import SwiftUI
import SwiftData

private enum CultureTab: Hashable {
    case home
    case recipes
    case places
    case drinks
    case community
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CommunityContribution.createdAt, order: .reverse)
    private var contributions: [CommunityContribution]
    @State private var selectedTab: CultureTab = .home
    @State private var showingContributionForm = false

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
                modelContext.insert(contribution)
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
                            Text(contribution.details)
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
    @State private var details = ""

    let onSave: (CommunityContribution) -> Void

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
                    TextField("Historia, recomendación o preparación", text: $details, axis: .vertical)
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
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines)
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
        .modelContainer(for: CommunityContribution.self, inMemory: true)
}
