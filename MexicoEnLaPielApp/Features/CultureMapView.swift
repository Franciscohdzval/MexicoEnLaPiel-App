import MapKit
import SwiftUI
import UIKit

private struct MapExperienceTarget: Identifiable {
    let post: FeedPost
    let location: CulturalPlace
    var id: String { "\(post.id)|\(location.id)" }
}

private enum ExploreSearchMode: String, CaseIterable {
    case destination = "Destino"
    case element = "Elemento"
}

private enum ExplorePresentation {
    case map, list
}
private enum ExploreRanking: String, CaseIterable {
    case likes = "Me gusta"
    case stars = "Nota comunidad"
}


struct CultureMapView: View {
    let posts: [FeedPost]
    let memories: [CulturalMemory]
    let likeCounts: [String: Int]
    let onRecordExperience: (CulturalMemory) -> Void
    let onAdd: () -> Void

    @State private var position: MapCameraPosition = .region(Self.mexicoRegion)
    @State private var selectedKind: ContributionKind?
    @State private var smartFilter: String?
    @State private var selectedTargetID: String?
    @State private var searchMode: ExploreSearchMode = .destination
    @State private var resolvedState: CulturalPlace?
    @State private var query = ""
    @State private var appliedQuery = ""
    @State private var detail: MapExperienceTarget?
    @State private var presentation: ExplorePresentation = .map
    @FocusState private var searchFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var locationService = NearbyLocationService()
    @State private var nearbyEnabled = false
    @State private var radius = 15.0
    @State private var nearbyOrder: NearbyOrder = .likes
    @State private var ranking: ExploreRanking = .likes
    @State private var venues: [NearbyVenue] = []
    @State private var venueDetail: NearbyVenue?
    @State private var searchingVenues = false
    @State private var venueSearchFailed = false
    @State private var searchRevision = 0
    @State private var remoteResults: [FeedPost] = []
    @State private var nextSearchCursor: String?
    @State private var searchLoading = false
    @State private var searchError = false
    @State private var retryAppend = false

    private var searchablePosts: [FeedPost] {
        guard !appliedQuery.isEmpty else { return posts }
        let localIDs = Set(posts.map(\.id))
        return posts + remoteResults.filter { !localIDs.contains($0.id) }
    }

    @MainActor private func loadDiscoveryPage(append: Bool = false) async {
        let term = appliedQuery
        let mode = searchMode
        let cursor = append ? nextSearchCursor : nil
        guard !term.isEmpty, !append || cursor != nil else { return }
        searchLoading = true
        searchError = false
        retryAppend = append
        do {
            let page = try await RemoteCommunity.shared.discoveryPage(query: term, destination: mode == .destination, cursor: cursor)
            guard !Task.isCancelled, term == appliedQuery, mode == searchMode else { return }
            if append {
                let seen = Set(remoteResults.map(\.id))
                remoteResults += page.posts.filter { !seen.contains($0.id) }
            } else { remoteResults = page.posts }
            nextSearchCursor = page.nextCursor
        } catch {
            guard !Task.isCancelled, term == appliedQuery, mode == searchMode else { return }
            searchError = true
        }
        if term == appliedQuery && mode == searchMode { searchLoading = false }
    }
    @State private var locationAlert = false

    private static let mexicoRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
        span: MKCoordinateSpan(latitudeDelta: 19, longitudeDelta: 19)
    )

    private var filters: [String] {
        guard let selectedKind else { return [] }
        return CulturalKeyword.choices(for: selectedKind).map(\.title)
    }

    private func distance(to target: MapExperienceTarget) -> CLLocationDistance? {
        guard nearbyEnabled, let location = locationService.location else { return nil }
        let coordinate = target.location.coordinate
        return location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    private func rating(for target: MapExperienceTarget) -> Double? {
        target.post.communityRating(at: target.location)?.average
    }

    private func searchRegion(_ query: String) -> MexicoMacroregion? {
        let term = MexicanStates.normalized(query)
        return MexicoMacroregion.allCases.first {
            term == MexicanStates.normalized($0.title) ||
                term == MexicanStates.normalized($0.title + " de México")
        }
    }

    private func matchesDestination(_ location: CulturalPlace, query: String) -> Bool {
        if let area = searchRegion(query) {
            if let state = MexicanStates.state(in: location.region) { return area.states.contains(state) }
            return MexicanStates.normalized(location.municipality) == MexicanStates.normalized(area.title + " de México")
        }
        if let state = MexicanStates.state(in: query) {
            return MexicanStates.state(in: location.region) == state ||
                MexicanStates.normalized(location.municipality) == MexicanStates.normalized(state)
        }
        return DestinationSearch.matches(query, in: location.displayName)
    }

    private var targets: [MapExperienceTarget] {
        let results = searchablePosts.flatMap { post -> [MapExperienceTarget] in
            guard selectedKind == nil || post.kind == selectedKind,
                  smartFilter == nil || post.matchesSmartFilter(smartFilter ?? "") else { return [] }
            if !appliedQuery.isEmpty && searchMode == .element {
                let text = ([post.title] + post.tags).joined(separator: " ")
                guard DestinationSearch.matchesText(appliedQuery, in: text) else { return [] }
            }

            var locations = post.mapLocations
            if !appliedQuery.isEmpty && searchMode == .destination {
                if let state = MexicanStates.state(in: appliedQuery), post.hasBroadCoverage {
                    let precise = locations.filter { !$0.isApproximateCoverage && matchesDestination($0, query: appliedQuery) }
                    if !precise.isEmpty {
                        locations = precise
                    } else {
                        guard post.coverageStates.contains(state), let resolvedState,
                              resolvedState.region == state else { return [] }
                        locations = [CulturalPlace(id: "\(post.id)-coverage-\(state)", municipality: "Cobertura aproximada",
                                                   region: state, latitude: resolvedState.latitude,
                                                   longitude: resolvedState.longitude)]
                    }
                } else if let area = searchRegion(appliedQuery), post.isNationwide {
                    locations = [CulturalPlace(id: "\(post.id)-coverage-\(area.rawValue)",
                                               municipality: area.title + " de México", region: "Cobertura aproximada",
                                               latitude: area.coordinate.latitude, longitude: area.coordinate.longitude)]
                } else {
                    locations = locations.filter { matchesDestination($0, query: appliedQuery) }
                }
            }
            return locations.compactMap { location in
                if nearbyEnabled && location.isApproximateCoverage { return nil }
                let target = MapExperienceTarget(post: post, location: location)
                if nearbyEnabled {
                    guard let distance = distance(to: target), distance <= radius * 1000 else { return nil }
                }
                return target
            }
        }
        guard nearbyEnabled else {
            return results.sorted { lhs, rhs in
                let leftRating = rating(for: lhs) ?? 0
                let rightRating = rating(for: rhs) ?? 0
                let leftLikes = likeCounts[lhs.post.id, default: 0]
                let rightLikes = likeCounts[rhs.post.id, default: 0]
                if ranking == .stars && leftRating != rightRating { return leftRating > rightRating }
                if leftLikes != rightLikes { return leftLikes > rightLikes }
                if leftRating != rightRating { return leftRating > rightRating }
                return lhs.id < rhs.id
            }
        }
        return results.sorted { lhs, rhs in
            let leftLikes = max(0, likeCounts[lhs.post.id, default: 0])
            let rightLikes = max(0, likeCounts[rhs.post.id, default: 0])
            let leftRating = rating(for: lhs) ?? 0
            let rightRating = rating(for: rhs) ?? 0
            if nearbyOrder == .stars && leftRating != rightRating { return leftRating > rightRating }
            if nearbyOrder != .distance && leftLikes != rightLikes { return leftLikes > rightLikes }
            if nearbyOrder != .distance && leftRating != rightRating { return leftRating > rightRating }
            let leftDistance = distance(to: lhs) ?? .greatestFiniteMagnitude
            let rightDistance = distance(to: rhs) ?? .greatestFiniteMagnitude
            return leftDistance == rightDistance ? lhs.id < rhs.id : leftDistance < rightDistance
        }
    }

    private var venueSearchKey: String {
        guard nearbyEnabled, let location = locationService.location else { return "" }
        return "\(location.timestamp.timeIntervalSince1970)|\(radius)|\(selectedKind?.rawValue ?? "all")|\(searchRevision)"
    }

    private func discoveryCard(_ target: MapExperienceTarget) -> some View {
        MapDiscoveryCard(target: target,
                         likes: max(0, likeCounts[target.post.id, default: 0]),
                         rating: rating(for: target),
                         ratingCount: target.post.communityRating(at: target.location)?.count,
                         distance: distance(to: target))
    }

    private var selectedTarget: MapExperienceTarget? {
        targets.first { $0.id == selectedTargetID }
    }

    private var suggestions: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        var seen = Set<String>()
        let candidates: [String]
        if searchMode == .destination {
            candidates = MexicanStates.names + MexicoMacroregion.allCases.map(\.title) +
                posts.flatMap { $0.mapLocations.flatMap { [$0.municipality, $0.region, $0.displayName] } }
        } else {
            candidates = posts.filter { selectedKind == nil || $0.kind == selectedKind }.map(\.title)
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
        .prefix(4).map(\.0)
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
            .sheet(item: $venueDetail) { venue in NearbyVenueDetail(venue: venue) }
            .alert("Ubicación", isPresented: $locationAlert) {
                if locationService.status == .denied {
                    Button("Abrir Configuración") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } else {
                    Button("Reintentar") { locationService.request() }
                }
                Button("Cancelar", role: .cancel) { stopNearby() }
            } message: {
                Text(locationService.message)
            }
            .onChange(of: locationService.status) { _, status in
                if nearbyEnabled && (status == .denied || status == .failed) { locationAlert = true }
            }
            .onChange(of: locationService.location?.timestamp) { _, _ in
                if nearbyEnabled { updateCamera() }
            }
            .task(id: venueSearchKey) {
                guard !venueSearchKey.isEmpty, let location = locationService.location else {
                    venues = []
                    searchingVenues = false
                    venueSearchFailed = false
                    return
                }
                searchingVenues = true
                venueSearchFailed = false
                venues = []
                let results = await NearbyVenueSearch.search(around: location, radius: radius, kind: selectedKind)
                guard !Task.isCancelled else { return }
                venues = results.venues
                venueSearchFailed = results.failed
                searchingVenues = false
            }
            .sheet(item: $detail) { target in
                MapDiscoveryDetail(target: target, memories: memories, onRecordExperience: onRecordExperience)
            }
            .onChange(of: selectedKind) { _, _ in
                smartFilter = nil
                updateCamera()
            }
            .onChange(of: smartFilter) { _, _ in updateCamera() }
            .onChange(of: appliedQuery) { _, _ in updateCamera() }
            .onChange(of: resolvedState) { _, _ in updateCamera() }
            .task(id: query) {
                let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard !Task.isCancelled else { return }
                if !value.isEmpty && nearbyEnabled { stopNearby() }
                if appliedQuery != value {
                    appliedQuery = value
                    selectedTargetID = nil
                }
            }
            .task(id: searchMode.rawValue + "|" + appliedQuery) {
                remoteResults = []
                nextSearchCursor = nil
                searchError = false
                searchLoading = false
                guard !appliedQuery.isEmpty else { return }
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                await loadDiscoveryPage()
            }
            .task(id: searchMode == .destination ? appliedQuery : "") {
                resolvedState = nil
                guard searchMode == .destination, let state = MexicanStates.state(in: appliedQuery) else { return }
                let geocoder = CLGeocoder()
                guard let placemark = try? await geocoder.geocodeAddressString(state + ", México").first,
                      !Task.isCancelled, placemark.isoCountryCode == "MX",
                      let coordinate = placemark.location?.coordinate else { return }
                resolvedState = CulturalPlace(id: "state-" + state, municipality: "Cobertura aproximada",
                                              region: state, latitude: coordinate.latitude, longitude: coordinate.longitude)
            }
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
                if #available(iOS 26.0, *) {
                    Button(action: onAdd) {
                        Image(systemName: "plus").font(.system(size: 16, weight: .semibold))
                    }
                    .culturalGlassButtonStyle(prominent: true)
                    .accessibilityLabel("Compartir una historia")
                }
            }

            Picker("Buscar por", selection: $searchMode) {
                Text("Destino").tag(ExploreSearchMode.destination)
                Text("Elemento").tag(ExploreSearchMode.element)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Buscar por destino o elemento")
            .onChange(of: searchMode) { _, _ in
                query = ""
                appliedQuery = ""
                selectedTargetID = nil
                searchFocused = false
            }

            searchBar
            if !appliedQuery.isEmpty {
                if searchLoading { ProgressView("Buscando en la comunidad…").font(.caption) }
                if searchError {
                    Button("No se pudo completar la búsqueda en línea. Reintentar") {
                        Task { await loadDiscoveryPage(append: retryAppend) }
                    }.font(.caption)
                }
                if nextSearchCursor != nil && !searchLoading {
                    Button("Cargar más resultados") { Task { await loadDiscoveryPage(append: true) } }
                        .font(.caption.weight(.semibold))
                }
            }
            nearbyControls

            categoryFilters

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
            Color.clear
                .culturalNavigationGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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

    private var nearbyControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Button {
                    if nearbyEnabled { stopNearby() } else { startNearby() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: nearbyEnabled ? "location.fill" : "location")
                            .font(.system(size: 14, weight: .semibold))
                        Text(nearbyEnabled ? "Cerca de mí" : "Explorar cerca de mí")
                            .font(.subheadline.weight(.semibold))
                        if nearbyEnabled && (locationService.status == .locating || locationService.status == .requesting) {
                            ProgressView().tint(AppColors.verde)
                        }
                    }
                    .foregroundStyle(nearbyEnabled ? AppColors.crema : AppColors.verde)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(nearbyEnabled ? AppColors.verdeFondo : AppColors.verde.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint(nearbyEnabled ? "Desactiva la búsqueda cercana" : "Usa tu ubicación actual")
                if nearbyEnabled {
                    Menu {
                        ForEach([5.0, 15.0, 50.0], id: \.self) { value in
                            Button {
                                radius = value
                                updateCamera()
                            } label: {
                                if radius == value { Label("\(Int(value)) km", systemImage: "checkmark") }
                                else { Text("\(Int(value)) km") }
                            }
                        }
                    } label: {
                        Label("\(Int(radius)) km", systemImage: "scope")
                            .font(.caption.weight(.semibold)).foregroundStyle(AppColors.tinta)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        ForEach(NearbyOrder.allCases, id: \.self) { order in
                            Button { nearbyOrder = order } label: {
                                if nearbyOrder == order { Label(order.rawValue, systemImage: "checkmark") }
                                else { Text(order.rawValue) }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppColors.verde)
                            .frame(width: 34, height: 34)
                            .background(AppColors.verde.opacity(0.1), in: Circle())
                    }
                    .accessibilityLabel("Ordenar resultados")
                }
                Spacer(minLength: 0)
            }
            if nearbyEnabled && !locationService.locality.isEmpty {
                Label(locationService.locality, systemImage: "mappin.and.ellipse")
                    .font(.caption.weight(.semibold)).foregroundStyle(AppColors.tinta)
            }
            if nearbyEnabled {
                Text("Ordenar por \(nearbyOrder.rawValue.lowercased()) · Las notas provienen de experiencias aprobadas.")
                    .font(.caption2).foregroundStyle(AppColors.tinta.opacity(0.62))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(LinearGradient(colors: [AppColors.verde.opacity(0.08), AppColors.superficie],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .trailing) { NearbyFretwork().frame(width: 100).clipped() }
                .allowsHitTesting(false)
        }
    }

    private var venueSearchNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark").foregroundStyle(AppColors.oro)
            Text("No se pudieron consultar los lugares de Apple Maps.")
                .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.7))
            Spacer(minLength: 0)
            Button("Reintentar") { searchRevision += 1 }
                .font(.caption.weight(.semibold)).foregroundStyle(AppColors.verde)
        }
        .padding(12)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
    }

    private func startNearby() {
        searchFocused = false
        query = ""
        appliedQuery = ""
        selectedTargetID = nil
        nearbyEnabled = true
        locationService.request()
    }

    private func stopNearby() {
        nearbyEnabled = false
        locationService.stop()
        venues = []
        selectedTargetID = nil
        updateCamera()
    }

    private var presentationToggle: some View {
        Picker("Vista", selection: $presentation) {
            Label("Mapa", systemImage: "map").tag(ExplorePresentation.map)
            Label("Lista", systemImage: "list.bullet").tag(ExplorePresentation.list)
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .frame(width: 96)
        .onChange(of: presentation) { _, _ in searchFocused = false }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppColors.verde)
            TextField(searchMode == .destination ? "Ciudad, estado o región" : "Nombre del elemento", text: $query)
                .font(.subheadline)
                .textInputAutocapitalization(searchMode == .destination ? .words : .sentences)
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { applySearch(query) }
                .accessibilityLabel(searchMode == .destination ? "Buscar destino" : "Buscar elemento")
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

    @ViewBuilder private var categoryFilters: some View {
        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                categoryButton("Todo", symbol: "square.grid.2x2", kind: nil)
                categoryButton("Platillos", symbol: "fork.knife", kind: .recipe)
                categoryButton("Lugares", symbol: "mappin.and.ellipse", kind: .place)
                categoryButton("Bebidas", symbol: "cup.and.saucer.fill", kind: .drink)
            }
        } else {
            HStack(spacing: 5) {
                categoryButton("Todo", symbol: "square.grid.2x2", kind: nil)
                categoryButton("Platillos", symbol: "fork.knife", kind: .recipe)
                categoryButton("Lugares", symbol: "mappin.and.ellipse", kind: .place)
                categoryButton("Bebidas", symbol: "cup.and.saucer.fill", kind: .drink)
            }
        }
    }

    private func categoryButton(_ title: String, symbol: String, kind: ContributionKind?) -> some View {
        let active = selectedKind == kind
        return Button {
            selectedKind = kind
            smartFilter = nil
            searchFocused = false
        } label: {
            HStack(spacing: 3) {
                if let kind {
                    CulturalCategoryIllustration(kind: kind, size: 22, selected: active)
                } else {
                    Image(systemName: symbol).frame(width: 20, height: 22)
                }
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? .white : AppColors.tinta.opacity(0.78))
            .padding(.horizontal, 5).padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .culturalControlGlass(selected: active)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var map: some View {
        Map(position: $position, selection: $selectedTargetID) {
            if nearbyEnabled, let location = locationService.location {
                Annotation("Tu ubicación", coordinate: location.coordinate) {
                    ZStack {
                        Circle().fill(AppColors.talavera.opacity(0.22)).frame(width: 34, height: 34)
                        Circle().fill(AppColors.talavera).frame(width: 15, height: 15)
                            .overlay(Circle().stroke(.white, lineWidth: 3))
                    }
                    .accessibilityLabel("Tu ubicación")
                }
                ForEach(venues) { venue in
                    Annotation(venue.name, coordinate: venue.coordinate) {
                        Button { venueDetail = venue } label: {
                            CulturalKindSymbol(kind: venue.kind, size: 18)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 31, height: 31)
                                .background(venue.kind.accentColor, in: Circle())
                                .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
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
                        .culturalNavigationGlass(in: Circle())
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
                Label(nearbyEnabled ? "\(targets.count) historias · \(venues.count) lugares" : "\(targets.count) \(targets.count == 1 ? "hallazgo" : "hallazgos")", systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                Spacer()
                if !nearbyEnabled { rankingMenu }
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
                    discoveryCard(selectedTarget)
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
                                discoveryCard(target)
                                    .frame(width: 285)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            if nearbyEnabled && !venues.isEmpty {
                Text("También en Apple Maps · sin valoraciones de la app")
                    .font(.caption2.weight(.semibold)).foregroundStyle(AppColors.tinta.opacity(0.6))
                    .padding(.horizontal, 18)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(venues) { venue in
                            Button { venueDetail = venue } label: { NearbyVenueCard(venue: venue).frame(width: 265) }
                                .buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                }
            }
            if nearbyEnabled && venueSearchFailed {
                venueSearchNotice.padding(.horizontal, 16)
            }
            if nearbyEnabled && searchingVenues {
                ProgressView("Buscando lugares cercanos…").font(.caption).padding(.horizontal, 18)
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .culturalNavigationGlass(in: RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(AppColors.linea.opacity(0.6), lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 16, y: 5)
        .padding(.horizontal, 10)
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(targets.count) \(targets.count == 1 ? "hallazgo" : "hallazgos")")
                        .font(.title3.weight(.bold)).foregroundStyle(AppColors.tinta)
                    Spacer()
                    if !nearbyEnabled { rankingMenu }
                }.padding(.vertical, 5)
                if targets.isEmpty && !searchLoading && (!nearbyEnabled || (venues.isEmpty && !searchingVenues && !venueSearchFailed)) {
                    ContentUnavailableView("Sin resultados", systemImage: "map", description: Text("Prueba otro destino o cambia los filtros."))
                }
                ForEach(targets) { target in
                    HStack(spacing: 8) {
                        Button { detail = target } label: { discoveryCard(target) }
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
                if nearbyEnabled && venueSearchFailed { venueSearchNotice }
                if nearbyEnabled && searchingVenues { ProgressView("Buscando lugares cercanos…") }
                if nearbyEnabled && !venues.isEmpty {
                    Text("Lugares de Apple Maps")
                        .font(.headline).foregroundStyle(AppColors.tinta).padding(.top, 8)
                    Text("Sin likes ni notas de la app. Ordenados por distancia.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(venues) { venue in
                        Button { venueDetail = venue } label: { NearbyVenueCard(venue: venue) }
                            .buttonStyle(.plain)
                    }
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

    private var rankingMenu: some View {
        Menu {
            Picker("Ordenar", selection: $ranking) {
                ForEach(ExploreRanking.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label("Ordenar", systemImage: "arrow.up.arrow.down")
                .font(.caption.weight(.semibold)).foregroundStyle(AppColors.verde)
        }
    }

    private func applySearch(_ value: String) {
        if nearbyEnabled { stopNearby() }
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
        if nearbyEnabled {
            guard let coordinate = locationService.location?.coordinate else { return }
            let latitudeDelta = max(0.08, radius * 2.7 / 111)
            let longitudeDelta = min(180, latitudeDelta / max(0.2, cos(coordinate.latitude * .pi / 180)))
            withAnimation(.easeInOut(duration: 0.3)) {
                position = .region(MKCoordinateRegion(center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)))
            }
            return
        }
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
            CulturalCategoryIllustration(kind: kind, size: selected ? 30 : 25, selected: selected)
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
    var likes: Int? = nil
    var rating: Double? = nil
    var ratingCount: Int? = nil
    var distance: CLLocationDistance? = nil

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
                if let likes {
                    HStack(spacing: 8) {
                        Label("\(likes)", systemImage: "heart.fill").foregroundStyle(AppColors.chile)
                        if let rating {
                            Label("\(rating.formatted(.number.precision(.fractionLength(1))))/5 · \(ratingCount ?? 0)", systemImage: "star.fill")
                                .foregroundStyle(AppColors.oro)
                                .accessibilityLabel("\(rating.formatted(.number.precision(.fractionLength(1)))) de 5, \(ratingCount ?? 0) valoraciones")
                        } else {
                            Label("Sin valoración", systemImage: "star").foregroundStyle(.secondary)
                        }
                        if let distance {
                            Text(nearbyDistanceLabel(distance)).foregroundStyle(.secondary)
                        }
                    }.font(.caption2.weight(.semibold))
                }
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
    @State private var downloaded: Data?

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let data = post.photoData ?? downloaded, let image = UIImage(data: data) {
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
        .task(id: post.id) {
            downloaded = nil
            guard post.ownerID != nil, post.photoData == nil, post.imageName == nil else { return }
            let data = await RemoteCommunity.shared.discoveryPhoto(post.id)
            if !Task.isCancelled { downloaded = data }
        }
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
                    CulturalStorySections(kind: target.post.kind, history: target.post.details, preparation: target.post.preparation)
                    Text("Compartido por \(target.post.author)")
                        .font(.footnote)
                        .foregroundStyle(AppColors.tinta.opacity(0.62))
                    Button { recording = true } label: {
                        Label(existing != nil ? "Actualizar experiencia" : (target.post.kind == .place ? "Registrar visita" : "Registrar que lo probé"), systemImage: "star.circle")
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
