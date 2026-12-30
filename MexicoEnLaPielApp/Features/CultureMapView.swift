import MapKit
import SwiftUI
import UIKit

private struct MapExperienceTarget: Identifiable {
    let post: FeedPost
    let location: CulturalPlace
    var id: String { "\(post.id)|\(location.id)" }
}

private enum ExplorePresentation {
    case map, list
}

struct CultureMapView: View {
    let posts: [FeedPost]
    let memories: [CulturalMemory]
    let onRecordExperience: (CulturalMemory) -> Void

    @State private var position: MapCameraPosition = .region(Self.mexicoRegion)
    @State private var selectedKind: ContributionKind?
    @State private var smartFilter: String?
    @State private var selectedTargetID: String?
    @State private var query = ""
    @State private var appliedQuery = ""
    @State private var detail: MapExperienceTarget?
    @State private var presentation: ExplorePresentation = .map
    @FocusState private var searchFocused: Bool

    private static let mexicoRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
        span: MKCoordinateSpan(latitudeDelta: 19, longitudeDelta: 19)
    )

    private var filters: [String] {
        switch selectedKind {
        case .recipe: return ["Con chile", "Con carne", "Vegetariano", "Postre"]
        case .drink: return ["Con alcohol", "Sin alcohol", "Agua fresca", "Caliente"]
        default: return []
        }
    }

    private var targets: [MapExperienceTarget] {
        posts.flatMap { post -> [MapExperienceTarget] in
            guard selectedKind == nil || post.kind == selectedKind,
                  smartFilter == nil || post.matchesSmartFilter(smartFilter ?? "") else { return [] }
            let matchesPost = DestinationSearch.matchesText(appliedQuery, in: [
                post.title, post.details, post.author, post.tags.joined(separator: " ")
            ].joined(separator: " "))
            return post.mapLocations.compactMap { location in
                guard appliedQuery.isEmpty || matchesPost ||
                        DestinationSearch.matches(appliedQuery, in: location.displayName) else { return nil }
                return MapExperienceTarget(post: post, location: location)
            }
        }
    }

    private var selectedTarget: MapExperienceTarget? {
        targets.first { $0.id == selectedTargetID }
    }

    private var suggestions: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        var seen = Set<String>()
        let candidates = posts.flatMap { post in
            [post.title] + post.mapLocations.flatMap { [$0.municipality, $0.region, $0.displayName] }
        }
        let normalizedTerm = normalized(term)
        return candidates.compactMap { value -> (String, Int)? in
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = normalized(clean)
            guard !key.isEmpty, seen.insert(key).inserted else { return nil }
            if key == normalizedTerm { return (clean, 100) }
            if key.hasPrefix(normalizedTerm) { return (clean, 80) }
            if key.contains(normalizedTerm) { return (clean, 60) }
            if DestinationSearch.matches(term, in: clean) { return (clean, 40) }
            return nil
        }
        .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        .prefix(5).map(\.0)
    }

    var body: some View {
        NavigationStack {
            Group {
                if presentation == .map {
                    ZStack(alignment: .top) {
                        map
                        header
                    }
                } else {
                    VStack(spacing: 0) {
                        header
                        resultsList
                    }
                }
            }
            .background { PremiumPageBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $detail) { target in
                MapDiscoveryDetail(target: target, memories: memories, onRecordExperience: onRecordExperience)
            }
            .onChange(of: selectedKind) { _, _ in
                smartFilter = nil
                updateCamera()
            }
            .onChange(of: smartFilter) { _, _ in updateCamera() }
            .onChange(of: appliedQuery) { _, _ in updateCamera() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("GUÍA CULTURAL")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.7)
                        .foregroundStyle(AppColors.oro)
                    Text("Explorar México")
                        .font(.title2.weight(.bold))
                        .tracking(-0.7)
                        .foregroundStyle(AppColors.tinta)
                }
                Spacer()
                presentationToggle
            }

            searchBar

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryButton("Todo", symbol: "square.grid.2x2", kind: nil)
                    categoryButton("Platillos", symbol: "fork.knife", kind: .recipe)
                    categoryButton("Lugares", symbol: "mappin.and.ellipse", kind: .place)
                    categoryButton("Bebidas", symbol: "cup.and.saucer.fill", kind: .drink)
                }
            }

            if !filters.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filters, id: \.self) { filter in
                            Button {
                                smartFilter = smartFilter == filter ? nil : filter
                            } label: {
                                Label(filter, systemImage: smartFilter == filter ? "checkmark" : "slider.horizontal.3")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(smartFilter == filter ? AppColors.verde : AppColors.tinta.opacity(0.7))
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(AppColors.superficieElevada, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if searchFocused && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                suggestionPanel
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(AppColors.linea.opacity(0.55), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.14), radius: 16, y: 5)
                .padding(.horizontal, 8)
        }
        .padding(.top, 4)
        .zIndex(2)
    }

    private var presentationToggle: some View {
        HStack(spacing: 2) {
            toggleButton(.map, symbol: "map", label: "Mapa")
            toggleButton(.list, symbol: "list.bullet", label: "Lista")
        }
        .padding(3)
        .background(AppColors.superficieElevada, in: Capsule())
        .overlay(Capsule().stroke(AppColors.linea.opacity(0.6), lineWidth: 1))
    }

    private func toggleButton(_ value: ExplorePresentation, symbol: String, label: String) -> some View {
        Button {
            searchFocused = false
            presentation = value
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(presentation == value ? AppColors.crema : AppColors.tinta.opacity(0.65))
                .frame(width: 38, height: 36)
                .background(presentation == value ? AppColors.tinta : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(presentation == value ? .isSelected : [])
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppColors.verde)
            TextField("Ciudad, estado o nombre", text: $query)
                .font(.subheadline)
                .textInputAutocapitalization(.words)
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { applySearch(query) }
                .accessibilityLabel("Buscar destinos y publicaciones")
            if !query.isEmpty {
                Button {
                    query = ""
                    appliedQuery = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppColors.tinta.opacity(0.45))
                        .frame(width: 30, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Borrar búsqueda")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppColors.linea.opacity(0.65), lineWidth: 1))
    }

    private var suggestionPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if suggestions.isEmpty {
                Button { applySearch(query) } label: {
                    Label("Buscar «\(query)»", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppColors.tinta)
                        .padding(12)
                }
                .buttonStyle(.plain)
            } else {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button { applySearch(suggestion) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.up.left")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.verde)
                            Text(suggestion)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppColors.tinta)
                            Spacer()
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func categoryButton(_ title: String, symbol: String, kind: ContributionKind?) -> some View {
        let active = selectedKind == kind
        return Button {
            selectedKind = kind
            smartFilter = nil
            searchFocused = false
        } label: {
            HStack(spacing: 7) {
                if let kind {
                    CulturalCategoryIcon(kind: kind, size: 19)
                } else {
                    Image(systemName: symbol)
                }
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(active ? .white : AppColors.tinta.opacity(0.78))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(active ? AppColors.verdeFondo : AppColors.superficie, in: Capsule())
                .overlay(Capsule().stroke(active ? .clear : AppColors.linea.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var map: some View {
        Map(position: $position, selection: $selectedTargetID) {
            ForEach(targets) { target in
                Annotation(target.post.title, coordinate: target.location.coordinate, anchor: .bottom) {
                    MapPinBadge(kind: target.post.kind, selected: selectedTargetID == target.id)
                }
                .tag(target.id)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted))
        .mapControls { MapCompass() }
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: 12) {
                Button {
                    selectedTargetID = nil
                    updateCamera()
                } label: {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(AppColors.tinta)
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                        .shadow(color: .black.opacity(0.14), radius: 7, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ajustar mapa a los resultados")
                discoveryTray
            }
            .padding(.bottom, 12)
        }
    }

    private var discoveryTray: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("\(targets.count) \(targets.count == 1 ? "hallazgo" : "hallazgos")", systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                Spacer()
                Button { presentation = .list; searchFocused = false } label: {
                    Label("Ver lista", systemImage: "list.bullet")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColors.verde)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)

            if targets.isEmpty {
                Text("Prueba otro destino o cambia los filtros.")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.tinta.opacity(0.65))
                    .padding(.horizontal, 18)
            } else if let selectedTarget {
                Button { detail = selectedTarget } label: {
                    MapDiscoveryCard(target: selectedTarget)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(targets) { target in
                            Button {
                                selectedTargetID = target.id
                                focus(on: target)
                            } label: {
                                MapDiscoveryCard(target: target)
                                    .frame(width: 285)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(AppColors.linea.opacity(0.6), lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 16, y: 5)
        .padding(.horizontal, 10)
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("\(targets.count) \(targets.count == 1 ? "hallazgo" : "hallazgos")")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                    .padding(.vertical, 5)
                if targets.isEmpty {
                    ContentUnavailableView("Sin resultados", systemImage: "map", description: Text("Prueba otro destino o cambia los filtros."))
                }
                ForEach(targets) { target in
                    HStack(spacing: 8) {
                        Button { detail = target } label: { MapDiscoveryCard(target: target) }
                            .buttonStyle(.plain)
                        Button {
                            selectedTargetID = target.id
                            presentation = .map
                            focus(on: target)
                        } label: {
                            Image(systemName: "map")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AppColors.verde)
                                .frame(width: 42, height: 42)
                                .background(AppColors.superficieElevada, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ver \(target.post.title) en el mapa")
                    }
                    .padding(10)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .padding(16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background { PremiumPageBackground() }
    }

    private func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private func applySearch(_ value: String) {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        query = clean
        appliedQuery = clean
        searchFocused = false
        selectedTargetID = nil
    }

    private func focus(on target: MapExperienceTarget) {
        withAnimation(.easeInOut(duration: 0.3)) {
            position = .region(MKCoordinateRegion(center: target.location.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 0.8)))
        }
    }

    private func updateCamera() {
        selectedTargetID = nil
        let coordinates = targets.map { $0.location.coordinate }
        guard !coordinates.isEmpty else { return }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        guard let minLat = latitudes.min(), let maxLat = latitudes.max(),
              let minLon = longitudes.min(), let maxLon = longitudes.max() else { return }
        let region: MKCoordinateRegion
        if appliedQuery.isEmpty && selectedKind == nil && smartFilter == nil {
            region = Self.mexicoRegion
        } else {
            region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(latitudeDelta: max(0.8, (maxLat - minLat) * 1.8),
                                       longitudeDelta: max(0.8, (maxLon - minLon) * 1.8))
            )
        }
        withAnimation(.easeInOut(duration: 0.3)) { position = .region(region) }
    }
}

private struct MapPinBadge: View {
    let kind: ContributionKind
    let selected: Bool

    var body: some View {
        VStack(spacing: 0) {
            CulturalCategoryIcon(kind: kind, size: selected ? 23 : 19)
                .foregroundStyle(.white)
                .frame(width: selected ? 44 : 36, height: selected ? 44 : 36)
                .background(kind.accentColor.gradient, in: RoundedRectangle(cornerRadius: selected ? 16 : 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: selected ? 16 : 13, style: .continuous).stroke(.white.opacity(0.75), lineWidth: 1.5))
            Image(systemName: "triangle.fill")
                .font(.system(size: 8))
                .rotationEffect(.degrees(180))
                .foregroundStyle(kind.accentColor)
                .offset(y: -2)
        }
        .shadow(color: .black.opacity(0.24), radius: 4, y: 3)
    }
}

private struct MapDiscoveryCard: View {
    let target: MapExperienceTarget

    var body: some View {
        HStack(spacing: 12) {
            MapDiscoveryImage(post: target.post)
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(target.post.kind.title.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(target.post.kind.accentColor)
                Text(target.post.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                    .lineLimit(2)
                Label(target.location.displayName.isEmpty ? "México" : target.location.displayName, systemImage: "mappin")
                    .font(.caption)
                    .foregroundStyle(AppColors.tinta.opacity(0.63))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppColors.tinta.opacity(0.38))
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }
}

private struct MapDiscoveryImage: View {
    let post: FeedPost

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let data = post.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let name = post.imageName {
                    Image(name).resizable().scaledToFill()
                } else {
                    ZStack {
                        Rectangle().fill(post.kind.accentColor.gradient)
                        CulturalCategoryIcon(kind: post.kind, size: 32)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

private struct MapDiscoveryDetail: View {
    let target: MapExperienceTarget
    let memories: [CulturalMemory]
    let onRecordExperience: (CulturalMemory) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var recording = false

    private var existing: CulturalMemory? {
        memories.first { $0.postID == target.post.id && $0.locationID == target.location.id }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    MapDiscoveryImage(post: target.post)
                        .frame(height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Text(target.post.kind.title.uppercased())
                        .font(.caption.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(target.post.kind.accentColor)
                    Text(target.post.title)
                        .font(.largeTitle.weight(.bold))
                        .tracking(-1)
                        .foregroundStyle(AppColors.tinta)
                    Label(target.location.displayName.isEmpty ? "México" : target.location.displayName, systemImage: "mappin.and.ellipse")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.verde)
                    Text(target.post.details)
                        .font(.body)
                        .lineSpacing(4)
                        .foregroundStyle(AppColors.tinta)
                    Text("Compartido por \(target.post.author)")
                        .font(.footnote)
                        .foregroundStyle(AppColors.tinta.opacity(0.62))
                    Button { recording = true } label: {
                        Label(existing != nil ? "Actualizar mi diario" : (target.post.kind == .place ? "Registrar visita" : "Registrar que lo probé"), systemImage: "star.circle")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .foregroundStyle(.white)
                            .background(AppColors.verdeFondo, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Descubrimiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } }
            }
            .sheet(isPresented: $recording) {
                ExperienceRatingSheet(post: target.post, locationOverride: target.location.displayName,
                                      locationID: target.location.id, existing: existing, onSave: onRecordExperience)
            }
        }
    }
}
