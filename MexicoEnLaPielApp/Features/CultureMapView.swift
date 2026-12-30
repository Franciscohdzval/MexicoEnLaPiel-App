import MapKit
import SwiftUI

private struct MapExperienceTarget: Identifiable {
    let post: FeedPost
    let location: CulturalPlace
    var id: String { location.id }
}

private enum ExplorePresentation: String, CaseIterable {
    case map = "Mapa"
    case list = "Resultados"
}

struct CultureMapView: View {
    let posts: [FeedPost]
    let memories: [CulturalMemory]
    let onRecordExperience: (CulturalMemory) -> Void

    @State private var position: MapCameraPosition = .region(Self.mexicoRegion)
    @State private var selectedKind: ContributionKind?
    @State private var selectedSmartFilter: String?
    @State private var selectedPostID: String?
    @State private var destinationQuery = ""
    @State private var selectedExperience: MapExperienceTarget?
    @State private var presentation: ExplorePresentation = .map
    @FocusState private var searchFocused: Bool

    private static let mexicoRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
        span: MKCoordinateSpan(latitudeDelta: 19, longitudeDelta: 19)
    )

    private var visiblePosts: [FeedPost] {
        posts.filter { post in
            !matchingLocations(for: post).isEmpty
        }
    }

    private var visibleMapTargets: [MapExperienceTarget] {
        visiblePosts.flatMap { post in
            matchingLocations(for: post).map { MapExperienceTarget(post: post, location: $0) }
        }
    }

    private var smartFilters: [String] {
        switch selectedKind {
        case .recipe: return ["Con chile", "Con carne", "Vegetariano", "Postre"]
        case .drink: return ["Con alcohol", "Sin alcohol", "Agua fresca", "Caliente"]
        case .place, .none: return []
        }
    }

    private var destinationSuggestions: [String] {
        var seen = Set<String>()
        let allDestinations = posts.flatMap { post in
            [post.title] + post.mapLocations.flatMap { [$0.municipality, $0.region] }
        }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        let query = destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return Array(allDestinations.prefix(4)) }
        return allDestinations
            .filter { DestinationSearch.matches(query, in: $0) }
            .sorted { DestinationSearch.score(query, in: $0) > DestinationSearch.score(query, in: $1) }
            .prefix(4)
            .map { $0 }
    }

    private var selectedMapMarker: MapExperienceTarget? {
        visibleMapTargets.first { $0.location.id == selectedPostID }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                destinationSearch

                Picker("Vista de exploración", selection: $presentation) {
                    ForEach(ExplorePresentation.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 5)
                .padding(.bottom, 7)
                .background(PremiumPageBackground())

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        filterChip("Platillos", kind: .recipe)
                        filterChip("Bebidas", kind: .drink)
                        filterChip("Lugares", kind: .place)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .background(.regularMaterial)

                if !smartFilters.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(smartFilters, id: \.self) { smartFilterChip($0) }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .background(AppColors.crema.opacity(0.94))
                }

                if presentation == .map {
                Map(position: $position, selection: $selectedPostID) {
                    ForEach(visibleMapTargets) { target in
                        Marker(target.post.title, coordinate: target.location.coordinate)
                            .tint(target.post.kind.accentColor)
                            .tag(target.location.id)
                    }
                }
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .mapStyle(.standard(elevation: .realistic, emphasis: .muted))
                .overlay(alignment: .bottom) {
                    if let selectedMarker = selectedMapMarker {
                        let selectedPost = selectedMarker.post
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(spacing: 13) {
                                Image(systemName: selectedPost.kind.symbol)
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(selectedPost.kind.accentColor)
                                    .frame(width: 44, height: 44)
                                    .background(selectedPost.kind.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(selectedMarker.location.displayName.isEmpty ? selectedPost.kind.title : selectedMarker.location.displayName, systemImage: "mappin.and.ellipse")
                                        .font(.caption.weight(.medium)).foregroundStyle(AppColors.tinta.opacity(0.54))
                                    Text(selectedPost.title)
                                        .font(.system(size: 19, weight: .semibold, design: .serif)).foregroundStyle(AppColors.tinta)
                                    Text("Compartido por \(selectedPost.author)")
                                        .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.57))
                                }
                                Spacer(minLength: 0)
                            }
                            Button { selectedExperience = selectedMarker } label: {
                                Label(
                                    memories.contains { $0.postID == selectedPost.id && $0.locationID == selectedMarker.location.id } ? "Actualizar mi diario" : (selectedPost.kind == .place ? "Registrar visita" : "Registrar que lo probé"),
                                    systemImage: memories.contains { $0.postID == selectedPost.id && $0.locationID == selectedMarker.location.id } ? "checkmark.circle.fill" : "star.circle"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.verde)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.72), lineWidth: 1))
                        .shadow(color: AppColors.tinta.opacity(0.12), radius: 18, y: 8).padding(16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: selectedPostID)
                } else {
                    resultsList
                }
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Explorar México")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .sheet(item: $selectedExperience) { target in
                ExperienceRatingSheet(
                    post: target.post,
                    locationOverride: target.location.displayName,
                    locationID: target.location.id,
                    existing: memories.first { $0.postID == target.post.id && $0.locationID == target.location.id },
                    onSave: onRecordExperience
                )
            }
            .onChange(of: destinationQuery) { _, _ in
                selectedPostID = nil
            }
        }
    }

    private var resultsList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 12) {
                if visibleMapTargets.isEmpty {
                    ContentUnavailableView.search(text: destinationQuery)
                        .padding(.top, 36)
                } else {
                    ForEach(visibleMapTargets) { target in
                        Button {
                            selectedPostID = target.location.id
                            presentation = .map
                            focusMapOnMatchingPosts()
                        } label: {
                            HStack(spacing: 13) {
                                Image(systemName: target.post.kind.symbol)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(target.post.kind.accentColor)
                                    .frame(width: 46, height: 46)
                                    .background(target.post.kind.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(target.post.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppColors.tinta)
                                        .lineLimit(1)
                                    Label(target.location.displayName.isEmpty ? target.post.kind.title : target.location.displayName, systemImage: "mappin.and.ellipse")
                                        .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.58)).lineLimit(1)
                                    Text(target.post.details)
                                        .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.55)).lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "map").font(.caption.weight(.semibold)).foregroundStyle(AppColors.verde)
                            }
                            .padding(13)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(AppColors.linea.opacity(0.45), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background { PremiumPageBackground() }
    }

    private var destinationSearch: some View {
        VStack(spacing: 8) {
            HStack(spacing: 11) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColors.oro)
                TextField("Busca una ciudad, pueblo o estado", text: $destinationQuery)
                    .font(.subheadline)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .simultaneousGesture(TapGesture().onEnded { searchFocused = true })
                    .onSubmit {
                        searchFocused = false
                        focusMapOnMatchingPosts()
                    }
                    .accessibilityLabel("Buscar publicaciones en el mapa por destino")
                if !destinationQuery.isEmpty {
                    Button {
                        destinationQuery = ""
                        searchFocused = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppColors.tinta.opacity(0.42))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Borrar búsqueda del mapa")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppColors.linea.opacity(0.7), lineWidth: 1))

            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(AppColors.oro)
            Text(destinationQuery.isEmpty ? "Explora destinos con publicaciones en el mapa" : "\(visibleMapTargets.count) \(visibleMapTargets.count == 1 ? "resultado" : "resultados") en el mapa")
                    .foregroundStyle(AppColors.tinta.opacity(0.6))
                Spacer(minLength: 0)
            }
            .font(.caption)
            .padding(.horizontal, 3)

            if destinationSuggestions.isEmpty {
                if !destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label("No encontramos ese destino todavía", systemImage: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(AppColors.tinta.opacity(0.52))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 3)
                }
            } else if searchFocused || !destinationQuery.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(destinationSuggestions, id: \.self) { destination in
                            Button {
                                destinationQuery = destination
                                searchFocused = false
                                focusMapOnMatchingPosts()
                            } label: {
                                Text(destination)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(AppColors.verde)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(AppColors.superficieElevada, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background { PremiumPageBackground() }
    }

    private func focusMapOnMatchingPosts() {
        let coordinates = visibleMapTargets.map { $0.location.coordinate }
        guard !coordinates.isEmpty else { return }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        guard let minLatitude = latitudes.min(), let maxLatitude = latitudes.max(),
              let minLongitude = longitudes.min(), let maxLongitude = longitudes.max() else { return }

        let center = CLLocationCoordinate2D(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        position = .region(MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max(0.65, (maxLatitude - minLatitude) * 1.65),
                longitudeDelta: max(0.65, (maxLongitude - minLongitude) * 1.65)
            )
        ))
    }

    private func matchingLocations(for post: FeedPost) -> [CulturalPlace] {
        guard selectedKind == nil || post.kind == selectedKind,
              selectedSmartFilter == nil || post.matchesSmartFilter(selectedSmartFilter ?? "") else { return [] }
        let query = destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return post.mapLocations }
        if post.isNationwide { return post.mapLocations }
        let searchablePost = [post.title, post.details, post.author, post.tags.joined(separator: " ")].joined(separator: " ")
        if DestinationSearch.matchesText(query, in: searchablePost) {
            return post.mapLocations
        }
        return post.mapLocations.filter { DestinationSearch.matches(query, in: $0.displayName) }
    }

    private func filterChip(_ title: String, kind: ContributionKind?) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            selectedKind = isSelected ? nil : kind
            selectedSmartFilter = nil
            selectedPostID = nil
            focusMapOnMatchingPosts()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? .white : AppColors.tinta.opacity(0.72))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(isSelected ? AppColors.verdeFondo : AppColors.superficie, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? .clear : AppColors.linea.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func smartFilterChip(_ title: String) -> some View {
        let isSelected = selectedSmartFilter == title
        return Button {
            selectedSmartFilter = isSelected ? nil : title
            selectedPostID = nil
            focusMapOnMatchingPosts()
        } label: {
            HStack(spacing: 5) {
                if isSelected { Image(systemName: "checkmark") }
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? AppColors.crema : AppColors.tinta.opacity(0.65))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(isSelected ? AppColors.verde : AppColors.superficieElevada, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
