import SwiftUI
import UIKit
import CoreLocation

private enum FeedOrder: String, CaseIterable, Identifiable {
    case forYou
    case recent
    case popular

    var id: String { rawValue }
    var title: String {
        switch self {
        case .forYou: return "Para ti"
        case .recent: return "Recientes"
        case .popular: return "Más gustados"
        }
    }
    var symbol: String {
        switch self {
        case .forYou: return "sparkles"
        case .recent: return "clock"
        case .popular: return "heart.fill"
        }
    }
}

private struct NearbyFeedMatch: Identifiable {
    let post: FeedPost
    let distance: CLLocationDistance
    let location: CulturalPlace
    let rating: Int?
    var id: String { post.id }
}

struct FeedView: View {
    let posts: [FeedPost]
    let likedPostIDs: Set<String>
    let likeCounts: [String: Int]
    let onToggleLike: (String) -> Void
    let memories: [CulturalMemory]
    let onRecordExperience: (CulturalMemory) -> Void
    @Binding var savedPostIDs: Set<String>
    let onAdd: () -> Void
    let onOpenProfile: () -> Void
    let onOpenMap: () -> Void
    @AppStorage("userProfile.name") private var profileName = ""
    @State private var selectedKind: ContributionKind?
    @State private var selectedSmartFilter: String?
    @State private var feedOrder: FeedOrder = .forYou
    @State private var destinationQuery = ""
    @State private var selectedExperiencePost: FeedPost?
    @State private var selectedDetail: FeedPost?
    @State private var selectedNearbyMatch: NearbyFeedMatch?
    @State private var selectedAuthor: SharedCultureProfile?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var destinationSearchFocused: Bool
    @StateObject private var locationService = NearbyLocationService()
    @State private var nearbyEnabled = false
    @State private var nearbyRadius = 15.0
    @State private var nearbyOrder: NearbyOrder = .likes
    @State private var locationAlert = false
    @State private var nearbyVenues: [NearbyVenue] = []
    @State private var venueDetail: NearbyVenue?
    @State private var searchingVenues = false
    @State private var venueSearchFailed = false
    @State private var searchRevision = 0

    private var visiblePosts: [FeedPost] {
        let filtered = posts.filter { post in
            (selectedKind == nil || post.kind == selectedKind) &&
            (selectedSmartFilter.map { post.matchesSmartFilter($0) } ?? true)
        }
        switch feedOrder {
        case .forYou:
            let likedKinds = posts.filter { likedPostIDs.contains($0.id) }.reduce(into: [ContributionKind: Int]()) { counts, post in
                counts[post.kind, default: 0] += 1
            }
            return filtered.enumerated().sorted { lhs, rhs in
                let leftScore = likedKinds[lhs.element.kind, default: 0]
                let rightScore = likedKinds[rhs.element.kind, default: 0]
                return leftScore == rightScore ? lhs.offset < rhs.offset : leftScore > rightScore
            }.map(\.element)
        case .recent:
            return filtered.enumerated().sorted { lhs, rhs in
                let leftDate = lhs.element.publishedAt ?? .distantPast
                let rightDate = rhs.element.publishedAt ?? .distantPast
                return leftDate == rightDate ? lhs.offset < rhs.offset : leftDate > rightDate
            }.map(\.element)
        case .popular:
            return filtered.enumerated().sorted { lhs, rhs in
                let leftLikes = likeCounts[lhs.element.id, default: 0]
                let rightLikes = likeCounts[rhs.element.id, default: 0]
                return leftLikes == rightLikes ? lhs.offset < rhs.offset : leftLikes > rightLikes
            }.map(\.element)
        }
    }

    private var nearbyMatches: [NearbyFeedMatch] {
        guard nearbyEnabled, let location = locationService.location else { return [] }
        let matches = posts.compactMap { post -> NearbyFeedMatch? in
            guard !post.isNationwide,
                  selectedKind == nil || post.kind == selectedKind,
                  selectedSmartFilter == nil || post.matchesSmartFilter(selectedSmartFilter ?? "") else { return nil }
            let closest = post.mapLocations.compactMap { place -> (CulturalPlace, CLLocationDistance)? in
                let coordinate = place.coordinate
                let distance = location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
                return distance <= nearbyRadius * 1000 ? (place, distance) : nil
            }.min { $0.1 < $1.1 }
            guard let (place, distance) = closest else { return nil }
            let rating = memories.first { $0.postID == post.id && ($0.locationID == place.id || $0.locationID == nil) }?.rating
            return NearbyFeedMatch(post: post, distance: distance, location: place, rating: rating)
        }
        return matches.sorted { lhs, rhs in
            let leftLikes = max(0, likeCounts[lhs.id, default: 0])
            let rightLikes = max(0, likeCounts[rhs.id, default: 0])
            let leftRating = lhs.rating ?? 0
            let rightRating = rhs.rating ?? 0
            if nearbyOrder == .stars && leftRating != rightRating { return leftRating > rightRating }
            if nearbyOrder != .distance && leftLikes != rightLikes { return leftLikes > rightLikes }
            if nearbyOrder != .distance && leftRating != rightRating { return leftRating > rightRating }
            return lhs.distance == rhs.distance ? lhs.id < rhs.id : lhs.distance < rhs.distance
        }
    }

    private var nearbySearchKey: String {
        guard nearbyEnabled, let location = locationService.location else { return "" }
        return "\(location.timestamp.timeIntervalSince1970)|\(nearbyRadius)|\(selectedKind?.rawValue ?? "all")|\(searchRevision)"
    }

    private var smartFilters: [String] {
        switch selectedKind {
        case .recipe: return ["Con chile", "Con carne", "Vegetariano", "Postre"]
        case .drink: return ["Con alcohol", "Sin alcohol", "Agua fresca", "Caliente"]
        case .place, .none: return []
        }
    }

    private var featuredPost: FeedPost? {
        guard let first = visiblePosts.first, first.kind != .place else { return nil }
        return first
    }
    private var destinationResults: [FeedPost] {
        let query = destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return visiblePosts.filter { $0.matchesDestination(query) }
    }

    private var destinationSuggestions: [String] {
        var seen = Set<String>()
        let allDestinations = posts
            .flatMap { $0.mapLocations.flatMap { [$0.municipality, $0.region] } }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        let query = destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return Array(allDestinations.prefix(6)) }
        return allDestinations
            .filter { DestinationSearch.matches(query, in: $0) }
            .sorted { DestinationSearch.score(query, in: $0) > DestinationSearch.score(query, in: $1) }
            .prefix(6)
            .map { $0 }
    }

    private var remainingPosts: [FeedPost] {
        guard let featuredPost else { return visiblePosts }
        return visiblePosts.filter { $0.id != featuredPost.id }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    masthead

                    mapInvitation

                    destinationSearch

                    if destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        nearbyHomeControl
                    }

                    categoryFilters

                    if !nearbyEnabled {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(FeedOrder.allCases) { order in
                                    orderChip(order)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }


                    if !smartFilters.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(smartFilters, id: \.self) { smartFilterChip($0) }
                            }
                            .padding(.horizontal, 20)
                        }
                        .padding(.top, -15)
                    }

                    if destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if nearbyEnabled {
                            nearbyHomeResults
                        } else {
                            if let featuredPost {
                                FeaturedStoryCard(
                                    post: featuredPost,
                                    likeCount: likeCounts[featuredPost.id, default: 0],
                                    isLiked: likedPostIDs.contains(featuredPost.id),
                                    onLike: { onToggleLike(featuredPost.id) },
                                    isInJournal: memories.contains { $0.postID == featuredPost.id },
                                    onRecord: { selectedExperiencePost = featuredPost },
                                    onOpenMap: onOpenMap,
                                    onOpenAuthor: { selectedAuthor = .author(of: featuredPost, in: posts) },
                                    onOpenDetail: { selectedDetail = featuredPost }
                                )
                                    .padding(.horizontal, 18)
                            }

                            VStack(alignment: .leading, spacing: 14) {
                                HStack(alignment: .lastTextBaseline) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("DE NUESTRA GENTE")
                                            .font(.system(size: 10, weight: .bold)).tracking(1.7)
                                            .foregroundStyle(AppColors.oro)
                                        Text(selectedKind == .place ? "Lugares para descubrir" : "Más historias")
                                            .font(.system(size: 27, weight: .semibold, design: .serif))
                                            .tracking(-0.7).foregroundStyle(AppColors.tinta)
                                    }
                                    Spacer()
                                    Text("\(remainingPosts.count) publicaciones")
                                        .font(.caption.weight(.medium)).foregroundStyle(AppColors.tinta.opacity(0.52))
                                }
                                .padding(.horizontal, 20)
                                LazyVStack(spacing: 16) {
                                    ForEach(remainingPosts) { post in
                                        FeedPostCard(
                                            post: post,
                                            likeCount: likeCounts[post.id, default: 0],
                                            isLiked: likedPostIDs.contains(post.id),
                                            isSaved: savedPostIDs.contains(post.id),
                                            isInJournal: memories.contains { $0.postID == post.id },
                                            onLike: { onToggleLike(post.id) },
                                            onSave: { toggle(post.id, in: &savedPostIDs) },
                                            onRecord: { selectedExperiencePost = post },
                                            onOpenAuthor: { selectedAuthor = .author(of: post, in: posts) },
                                            onOpenDetail: { selectedDetail = post }
                                        )
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    } else {
                        destinationResultsSection
                    }

                    communityInvitation.padding(.horizontal, 18).padding(.bottom, 24)
                }
                .frame(width: geometry.size.width, alignment: .leading)
            }
            .background { PremiumPageBackground() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedDetail) { post in
                FeedDiscoveryDetail(
                    post: post, likes: likeCounts[post.id, default: 0], isLiked: likedPostIDs.contains(post.id),
                    existing: memories.first { $0.postID == post.id },
                    onLike: { onToggleLike(post.id) }, onRecordExperience: onRecordExperience
                )
            }
            .sheet(item: $venueDetail) { venue in NearbyVenueDetail(venue: venue) }
            .alert("Ubicación", isPresented: $locationAlert) {
                if locationService.status == .denied {
                    Button("Abrir Configuración") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } else {
                    Button("Reintentar") { locationService.request() }
                }
                Button("Cancelar", role: .cancel) { stopNearbyHome() }
            } message: { Text(locationService.message) }
            .onChange(of: locationService.status) { _, status in
                if nearbyEnabled && (status == .denied || status == .failed) { locationAlert = true }
            }
            .onChange(of: destinationQuery) { _, query in
                if nearbyEnabled && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { stopNearbyHome() }
            }
            .task(id: nearbySearchKey) {
                guard !nearbySearchKey.isEmpty, let location = locationService.location else {
                    nearbyVenues = []; searchingVenues = false; venueSearchFailed = false
                    return
                }
                searchingVenues = true
                venueSearchFailed = false
                nearbyVenues = []
                let result = await NearbyVenueSearch.search(around: location, radius: nearbyRadius, kind: selectedKind)
                guard !Task.isCancelled else { return }
                nearbyVenues = result.venues
                venueSearchFailed = result.failed
                searchingVenues = false
            }
            .sheet(item: $selectedAuthor) { profile in
                NavigationStack {
                    PublicCultureProfileView(profile: profile)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cerrar") { selectedAuthor = nil }
                            }
                        }
                }
            }
            .sheet(item: $selectedNearbyMatch) { match in
                ExperienceRatingSheet(
                    post: match.post, locationOverride: match.location.displayName, locationID: match.location.id,
                    existing: memories.first { $0.postID == match.id && ($0.locationID == match.location.id || $0.locationID == nil) },
                    onSave: onRecordExperience
                )
            }
            .sheet(item: $selectedExperiencePost) { post in
                ExperienceRatingSheet(
                    post: post,
                    existing: memories.first { $0.postID == post.id && $0.locationID == nil }
                        ?? memories.first { $0.postID == post.id },
                    onSave: onRecordExperience
                )
            }
        }
    }

    private func startNearbyHome() {
        destinationSearchFocused = false
        destinationQuery = ""
        nearbyEnabled = true
        locationService.request()
    }

    private func stopNearbyHome() {
        nearbyEnabled = false
        locationService.stop()
        nearbyVenues = []
    }

    private var nearbyHomeControl: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                Image(systemName: nearbyEnabled ? "location.fill" : "location")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppColors.verde)
                    .frame(width: 46, height: 46)
                    .background(AppColors.verde.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Cerca de ti")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppColors.tinta)
                    Text(nearbyEnabled && !locationService.locality.isEmpty
                         ? locationService.locality : "Sabores y lugares a tu alrededor")
                        .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.66))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                if nearbyEnabled {
                    Button { stopNearbyHome() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 21)).foregroundStyle(AppColors.tinta.opacity(0.44))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Desactivar ubicación cercana")
                } else {
                    Button(action: startNearbyHome) {
                        Text("Activar")
                            .font(.caption.weight(.bold)).foregroundStyle(AppColors.crema)
                            .padding(.horizontal, 13).padding(.vertical, 9)
                            .background(AppColors.verdeFondo, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Usar mi ubicación")
                }
            }
            if nearbyEnabled {
                if locationService.status == .locating || locationService.status == .requesting {
                    ProgressView("Buscando tu ubicación…").font(.caption)
                }
                HStack {
                    Menu {
                        ForEach([5.0, 15.0, 50.0], id: \.self) { value in
                            Button { nearbyRadius = value } label: {
                                if value == nearbyRadius { Label("\(Int(value)) km", systemImage: "checkmark") }
                                else { Text("\(Int(value)) km") }
                            }
                        }
                    } label: {
                        Label("\(Int(nearbyRadius)) km", systemImage: "scope")
                    }
                    Spacer()
                    Menu {
                        ForEach(NearbyOrder.allCases, id: \.self) { order in
                            Button { nearbyOrder = order } label: {
                                if order == nearbyOrder { Label(order.rawValue, systemImage: "checkmark") }
                                else { Text(order.rawValue) }
                            }
                        }
                    } label: {
                        Label("Ordenar · \(nearbyOrder.rawValue)", systemImage: "arrow.up.arrow.down")
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppColors.verde)
            }
        }
        .padding(15)
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(LinearGradient(colors: [AppColors.verde.opacity(0.12), AppColors.superficie],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .trailing) { NearbyFretwork().frame(width: 92).clipped() }
                .allowsHitTesting(false)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .strokeBorder(AppColors.verde.opacity(0.22), lineWidth: 1).allowsHitTesting(false)
        }
        .padding(.horizontal, 18)
    }

    private var nearbyHomeResults: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 4) {
                Text("GUÍA LOCAL")
                    .font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(AppColors.oro)
                Text("Historias cerca de ti")
                    .font(.system(size: 27, weight: .semibold, design: .serif))
                    .tracking(-0.7).foregroundStyle(AppColors.tinta)
                Text("Ordenadas por \(nearbyOrder.rawValue.lowercased()). Las notas son tus valoraciones locales.")
                    .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.6))
            }.padding(.horizontal, 20)
            if let _ = locationService.location {
                if nearbyMatches.isEmpty {
                    Text("No hay historias de la comunidad en este radio. Prueba otro radio o categoría.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                } else {
                    LazyVStack(spacing: 16) {
                        ForEach(nearbyMatches) { match in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 12) {
                                    Label(nearbyDistanceLabel(match.distance), systemImage: "location")
                                    Label("\(max(0, likeCounts[match.id, default: 0]))", systemImage: "heart.fill")
                                        .foregroundStyle(AppColors.chile)
                                    if let rating = match.rating {
                                        Label("\(rating)/5 · tu nota", systemImage: "star.fill")
                                            .foregroundStyle(AppColors.oro)
                                    } else {
                                        Label("Sin nota", systemImage: "star").foregroundStyle(.secondary)
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.verde)
                                .padding(.horizontal, 5)
                                FeedPostCard(
                                    post: match.post, likeCount: likeCounts[match.id, default: 0],
                                    isLiked: likedPostIDs.contains(match.id), isSaved: savedPostIDs.contains(match.id),
                                    isInJournal: memories.contains { $0.postID == match.id },
                                    onLike: { onToggleLike(match.id) }, onSave: { toggle(match.id, in: &savedPostIDs) },
                                    onRecord: { selectedNearbyMatch = match },
                                    onOpenAuthor: { selectedAuthor = .author(of: match.post, in: posts) },
                                    onOpenDetail: { selectedDetail = match.post }
                                )
                            }
                        }
                    }.padding(.horizontal, 16)
                }
                if selectedSmartFilter == nil {
                    if searchingVenues {
                        ProgressView("Buscando lugares de Apple Maps…").font(.caption).padding(.horizontal, 20)
                    }
                    if venueSearchFailed {
                        HStack {
                            Text("No se pudieron consultar los lugares de Apple Maps.").font(.caption)
                            Spacer()
                            Button("Reintentar") { searchRevision += 1 }.font(.caption.weight(.semibold))
                        }.padding(.horizontal, 20)
                    }
                    if !nearbyVenues.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("También cerca · Apple Maps")
                                .font(.headline).foregroundStyle(AppColors.tinta).padding(.horizontal, 20)
                            Text("Lugares sin likes ni notas de la app, ordenados por distancia.")
                                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(nearbyVenues) { venue in
                                        Button { venueDetail = venue } label: {
                                            NearbyVenueCard(venue: venue).frame(width: 270)
                                        }.buttonStyle(.plain)
                                    }
                                }.padding(.horizontal, 18)
                            }
                        }
                    }
                }
            }
        }
    }

    private var destinationSearch: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AppColors.oro)
                Text("DESCUBRE POR DESTINO")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(AppColors.tinta.opacity(0.64))
                Spacer()
                Image(systemName: "location.north.circle")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(AppColors.verde.opacity(0.75))
            }

            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColors.verde)
                TextField("Ciudad, pueblo o estado", text: $destinationQuery)
                    .font(.subheadline)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($destinationSearchFocused)
                    .simultaneousGesture(TapGesture().onEnded { destinationSearchFocused = true })
                    .onSubmit { destinationSearchFocused = false }
                    .accessibilityLabel("Buscar por ciudad, pueblo o estado")
                if !destinationQuery.isEmpty {
                    Button {
                        destinationQuery = ""
                        destinationSearchFocused = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppColors.tinta.opacity(0.38))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Borrar búsqueda")
                }
            }
            .padding(.horizontal, 15)
            .frame(height: 52)
            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(AppColors.linea.opacity(0.7), lineWidth: 1))
            .shadow(color: AppColors.tinta.opacity(0.035), radius: 12, y: 5)

            if !destinationSuggestions.isEmpty && (destinationSearchFocused || !destinationQuery.isEmpty) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(destinationSuggestions, id: \.self) { destination in
                            Button {
                                destinationQuery = destination
                                destinationSearchFocused = false
                            } label: {
                                Text(destination)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(AppColors.verde)
                                    .lineLimit(1)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(AppColors.superficieElevada, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 20)
    }

    private var destinationResultsSection: some View {
        let normalizedQuery = destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("GUÍA LOCAL")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.6)
                        .foregroundStyle(AppColors.oro)
                    Text(destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 27, weight: .semibold, design: .serif))
                        .tracking(-0.6)
                        .foregroundStyle(AppColors.tinta)
                }
                Spacer(minLength: 8)
                Text("\(destinationResults.count) \(destinationResults.count == 1 ? "historia" : "historias")")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColors.tinta.opacity(0.54))
            }
            .padding(.horizontal, 20)

            if normalizedQuery.count < 2 {
                Label("Sigue escribiendo para buscar destinos", systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(AppColors.tinta.opacity(0.58))
                    .padding(.horizontal, 20)
            } else if destinationResults.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    Image(systemName: "map.circle")
                        .font(.system(size: 27, weight: .light))
                        .foregroundStyle(AppColors.oro)
                    Text("Aún no hay historias de este destino.")
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(AppColors.tinta)
                    Text("Prueba otro lugar o aporta la primera recomendación para esta comunidad.")
                        .font(.subheadline)
                        .lineSpacing(3)
                        .foregroundStyle(AppColors.tinta.opacity(0.62))
                    Button(action: onAdd) {
                        Label("Compartir una historia", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.verde)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(AppColors.linea.opacity(0.58), lineWidth: 1))
                .padding(.horizontal, 18)
            } else {
                LazyVStack(spacing: 16) {
                    ForEach(destinationResults) { post in
                        FeedPostCard(
                            post: post,
                            likeCount: likeCounts[post.id, default: 0],
                            isLiked: likedPostIDs.contains(post.id),
                            isSaved: savedPostIDs.contains(post.id),
                            isInJournal: memories.contains { $0.postID == post.id },
                            onLike: { onToggleLike(post.id) },
                            onSave: { toggle(post.id, in: &savedPostIDs) },
                            onRecord: { selectedExperiencePost = post },
                            onOpenAuthor: { selectedAuthor = .author(of: post, in: posts) },
                                            onOpenDetail: { selectedDetail = post }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 9) {
                Image("BrandEmblem")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
                    .accessibilityHidden(true)
                Text("MÉXICO EN LA PIEL")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(HomeHeritageBackdrop.rose)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Button(action: onOpenProfile) {
                    Group {
                        if let initial = profileName.trimmingCharacters(in: .whitespacesAndNewlines).first {
                            Text(String(initial).uppercased())
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                        } else {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 20, weight: .medium))
                        }
                    }
                    .frame(width: 26, height: 26)
                }
                .culturalGlassButtonStyle()
                .accessibilityLabel(profileName.isEmpty ? "Crear perfil" : "Mi perfil")

                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 26, height: 26)
                }
                .culturalGlassButtonStyle(prominent: true)
                .accessibilityLabel("Compartir una historia")
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("México,\nhecho de historias.")
                    .font(.system(size: 35, weight: .semibold, design: .serif))
                    .tracking(-1.2)
                    .lineSpacing(-1)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Sabores, lugares y tradiciones que viven en quienes los comparten.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.78))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { HomeHeritageBackdrop() }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(LinearGradient(colors: [HomeHeritageBackdrop.rose.opacity(0.55), .white.opacity(0.06)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: Color(red: 0.04, green: 0.04, blue: 0.05).opacity(0.22), radius: 18, y: 8)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var mapInvitation: some View {
        Button(action: onOpenMap) {
            HStack(spacing: 13) {
                Image(systemName: "map.fill").font(.system(size: 17, weight: .medium)).foregroundStyle(AppColors.verde)
                    .frame(width: 44, height: 44).background(AppColors.verde.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text("México está aquí").font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.tinta)
                        .lineLimit(1).minimumScaleFactor(0.82)
                    Text("Explora historias por región").font(.caption).foregroundStyle(AppColors.tinta.opacity(0.58))
                        .lineLimit(1).minimumScaleFactor(0.82)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(AppColors.oro)
            }
            .padding(13).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(AppColors.linea.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain).padding(.horizontal, 18)
    }

    private var communityInvitation: some View {
        Button(action: onAdd) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("LA CULTURA SIGUE CONTIGO")
                        .font(.system(size: 9, weight: .bold)).tracking(1.2)
                        .foregroundStyle(AppColors.oro)
                    Text("Lo que sabes\ntambién es México.")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .tracking(-0.4).foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Label("Comparte tu historia", systemImage: "arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.82)).padding(.top, 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [
                            Color(red: 0.13, green: 0.23, blue: 0.21),
                            Color(red: 0.07, green: 0.12, blue: 0.12)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Circle().strokeBorder(MexicaSerpentEmblem.jade.opacity(0.45), lineWidth: 1)
                    MexicaSerpentEmblem()
                        .padding(7)
                }
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)
            }
            .padding(17)
            .background {
                ZStack(alignment: .trailing) {
                    LinearGradient(colors: [Color(red: 0.22, green: 0.10, blue: 0.16),
                                            Color(red: 0.39, green: 0.15, blue: 0.23),
                                            Color(red: 0.17, green: 0.14, blue: 0.17)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    MexicaGlyphPattern()
                        .opacity(0.55)
                        .frame(width: 175)
                        .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [MexicaSerpentEmblem.jade.opacity(0.5), .white.opacity(0.08)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var categoryFilters: some View {
        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                filterChip("Platillos", kind: .recipe)
                filterChip("Bebidas", kind: .drink)
                filterChip("Lugares", kind: .place)
            }
            .padding(.horizontal, 18)
        } else {
            HStack(spacing: 6) {
                filterChip("Platillos", kind: .recipe)
                filterChip("Bebidas", kind: .drink)
                filterChip("Lugares", kind: .place)
            }
            .padding(.horizontal, 16)
        }
    }

    private func filterChip(_ title: String, kind: ContributionKind) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                selectedKind = isSelected ? nil : kind
                selectedSmartFilter = nil
            }
        } label: {
            HStack(spacing: 4) {
                CulturalCategoryIllustration(kind: kind, size: 23)
                Text(title).font(.subheadline.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(isSelected ? .white : AppColors.tinta.opacity(0.78))
            .padding(.horizontal, 7).padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .culturalControlGlass(selected: isSelected)
        }
        .buttonStyle(.plain)
    }

    private func orderChip(_ order: FeedOrder) -> some View {
        let isSelected = feedOrder == order
        return Button {
            withAnimation(.snappy(duration: 0.22)) { feedOrder = order }
        } label: {
            Label(order.title, systemImage: order.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? .white : AppColors.tinta.opacity(0.65))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .culturalControlGlass(selected: isSelected)
        }
        .buttonStyle(.plain)
    }

    private func smartFilterChip(_ title: String) -> some View {
        let isSelected = selectedSmartFilter == title
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                selectedSmartFilter = isSelected ? nil : title
            }
        } label: {
            HStack(spacing: 5) {
                if isSelected { Image(systemName: "checkmark") }
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? .white : AppColors.tinta.opacity(0.66))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .culturalControlGlass(selected: isSelected)
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ id: String, in values: inout Set<String>) {
        if values.contains(id) { values.remove(id) } else { values.insert(id) }
    }
}

private struct FeaturedStoryCard: View {
    let post: FeedPost
    let likeCount: Int
    let isLiked: Bool
    let onLike: () -> Void
    let isInJournal: Bool
    let onRecord: () -> Void
    let onOpenMap: () -> Void
    let onOpenAuthor: () -> Void
    let onOpenDetail: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            cover
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpenDetail)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Abrir \(post.title)")
            LinearGradient(colors: [.clear, .black.opacity(0.07), .black.opacity(0.69)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    CulturalCategoryIcon(kind: post.kind, size: 16)
                    Text("HISTORIA DESTACADA").font(.system(size: 9, weight: .bold)).tracking(1.3)
                }
                .foregroundStyle(.white.opacity(0.9))
                Button(action: onOpenDetail) {
                    Text(post.title).font(.system(size: 31, weight: .semibold, design: .serif)).tracking(-0.8)
                        .foregroundStyle(.white).lineLimit(2)
                }.buttonStyle(.plain)
                Label(post.location.isEmpty ? post.kind.title : post.location, systemImage: "mappin.and.ellipse")
                    .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.88))
                Button(action: onOpenAuthor) {
                    Label(post.author, systemImage: "person.crop.circle")
                        .font(.caption.weight(.semibold)).foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            VStack {
                HStack(spacing: 7) {
                    Spacer()
                    Button(action: onLike) {
                        Label("\(likeCount)", systemImage: isLiked ? "heart.fill" : "heart")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isLiked ? AppColors.chile : AppColors.tinta)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(AppColors.superficie.opacity(0.94), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isLiked ? "Quitar me gusta. \(likeCount) me gusta" : "Me gusta. \(likeCount) me gusta")
                    Button(action: onOpenDetail) {
                        Image(systemName: "bubble.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppColors.tinta)
                            .frame(width: 35, height: 35)
                            .background(AppColors.superficie.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Comentar y valorar \(post.title)")
                    Button(action: onRecord) {
                        Image(systemName: isInJournal ? "checkmark" : "plus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppColors.verde)
                            .frame(width: 35, height: 35)
                            .background(AppColors.superficie.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isInJournal ? "Editar experiencia registrada" : (post.kind == .place ? "Registrar visita" : "Registrar que lo probé"))
                    Button(action: onOpenMap) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppColors.tinta)
                            .frame(width: 35, height: 35)
                            .background(AppColors.superficie.opacity(0.94), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Abrir el mapa")
                }
                Spacer()
            }
            .padding(14)
        }
        .frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 27, style: .continuous).stroke(.white.opacity(0.55), lineWidth: 1))
        .shadow(color: AppColors.verde.opacity(0.14), radius: 22, y: 12)
    }

    @ViewBuilder private var cover: some View {
        if let data = post.photoData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 320).clipped()
        } else if let imageName = post.imageName {
            Image(imageName).resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 320).clipped()
        } else {
            LinearGradient(colors: [post.kind.accentColor, AppColors.verde], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(CulturalCategoryIcon(kind: post.kind, size: 92).foregroundStyle(.white.opacity(0.30)))
        }
    }
}

private struct FeedPostCard: View {
    let post: FeedPost
    let likeCount: Int
    let isLiked: Bool
    let isSaved: Bool
    let isInJournal: Bool
    let onLike: () -> Void
    let onSave: () -> Void
    let onRecord: () -> Void
    let onOpenAuthor: () -> Void
    let onOpenDetail: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                cover
                LinearGradient(colors: [.clear, .black.opacity(0.53)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 5) {
                    Text(post.kind.singularTitle.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1.3).foregroundStyle(.white.opacity(0.86))
                    Text(post.title).font(.system(size: 23, weight: .semibold, design: .serif)).tracking(-0.45).foregroundStyle(.white)
                }.padding(16)
            }
            .frame(height: 220).clipped()
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpenDetail)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Abrir \(post.title)")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button(action: onOpenAuthor) {
                        HStack(spacing: 8) {
                            Text(String(post.author.prefix(1)).uppercased()).font(.caption.weight(.bold)).foregroundStyle(AppColors.verde)
                                .frame(width: 29, height: 29).background(AppColors.verde.opacity(0.08), in: Circle())
                            Text(post.author).font(.caption.weight(.semibold)).foregroundStyle(AppColors.tinta)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ver perfil de \(post.author)")
                    Spacer()
                Label(post.location.isEmpty ? post.kind.title : post.location, systemImage: "mappin.and.ellipse")
                    .font(.caption2.weight(.medium)).foregroundStyle(AppColors.tinta.opacity(0.54))
                    .lineLimit(1).truncationMode(.tail).frame(maxWidth: 145, alignment: .trailing)
                }
                Text(post.details).onTapGesture(perform: onOpenDetail).font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.69)).lineSpacing(3).lineLimit(3)
                HStack(spacing: 17) {
                    Button(action: onLike) {
                        Label("\(likeCount)", systemImage: isLiked ? "heart.fill" : "heart")
                            .foregroundStyle(isLiked ? AppColors.chile : AppColors.tinta.opacity(0.68))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isLiked ? "Quitar me gusta. \(likeCount) me gusta" : "Me gusta. \(likeCount) me gusta")
                    Button(action: onOpenDetail) {
                        Image(systemName: "bubble.left")
                            .foregroundStyle(AppColors.tinta.opacity(0.68))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Comentar y valorar \(post.title)")
                    Button(action: onSave) { Label(isSaved ? "Guardado" : "Guardar", systemImage: isSaved ? "bookmark.fill" : "bookmark").foregroundStyle(isSaved ? AppColors.chile : AppColors.tinta.opacity(0.68)) }.buttonStyle(.plain)
                    Button(action: onRecord) {
                        Label(isInJournal ? "Registrado" : "Registrar", systemImage: isInJournal ? "checkmark.circle.fill" : "star.circle")
                            .foregroundStyle(isInJournal ? AppColors.verde : AppColors.tinta.opacity(0.68))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isInJournal ? "Editar experiencia registrada" : (post.kind == .place ? "Registrar visita" : "Registrar que lo probé"))
                    Spacer()
                    if post.coordinate != nil { Image(systemName: "location.fill").font(.caption).foregroundStyle(AppColors.oro) }
                }.font(.caption.weight(.semibold))
            }
            .padding(15)
        }
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(AppColors.linea.opacity(0.48), lineWidth: 1))
        .shadow(color: AppColors.tinta.opacity(0.045), radius: 16, y: 7)
    }

    @ViewBuilder private var cover: some View {
        if let data = post.photoData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 220).clipped()
        } else if let imageName = post.imageName {
            Image(imageName).resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 220).clipped()
        } else {
            let colors: [Color] = post.kind == .place ? [AppColors.jade, Color(red: 0.20, green: 0.31, blue: 0.28)] : [AppColors.chile, Color(red: 0.84, green: 0.46, blue: 0.25)]
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(CulturalCategoryIcon(kind: post.kind, size: 60).foregroundStyle(.white.opacity(0.76)))
        }
    }
}


// Fine geometric lines inspired by the stone fretwork at Mitla.
private struct HomeHeritageBackdrop: View {
    static let rose = Color(red: 0.86, green: 0.56, blue: 0.65)

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.063, green: 0.067, blue: 0.078),
                             Color(red: 0.22, green: 0.12, blue: 0.17),
                             Color(red: 0.08, green: 0.09, blue: 0.11)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(colors: [Color(red: 0.49, green: 0.18, blue: 0.29).opacity(0.36), .clear],
                               center: .topTrailing, startRadius: 4, endRadius: 230)

                Canvas { context, size in
                    let origin = CGPoint(x: size.width + 4, y: size.height * 0.63)
                    for index in 0..<12 {
                        let radius = CGFloat(24 + index * 13)
                        let d = radius * 2
                        let arc = Path(ellipseIn: CGRect(x: origin.x - radius, y: origin.y - radius,
                                                         width: d, height: d))
                        context.stroke(arc, with: .color(Self.rose.opacity(0.16)), lineWidth: 0.8)
                    }
                    for row in 0..<5 {
                        let y = size.height - CGFloat(row * 12) - 5
                        var fret = Path()
                        fret.move(to: CGPoint(x: size.width * 0.54, y: y))
                        for step in 0..<5 {
                            let x = size.width * 0.54 + CGFloat(step) * 22
                            fret.addLine(to: CGPoint(x: x + 7, y: y))
                            fret.addLine(to: CGPoint(x: x + 7, y: y - 5))
                            fret.addLine(to: CGPoint(x: x + 15, y: y - 5))
                            fret.addLine(to: CGPoint(x: x + 15, y: y))
                            fret.addLine(to: CGPoint(x: x + 22, y: y))
                        }
                        context.stroke(fret, with: .color(Self.rose.opacity(0.20)), lineWidth: 1)
                    }
                }
                .mask {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                }
                HStack {
                    Spacer()
                    MexicaGlyphPattern()
                        .frame(width: geometry.size.width * 0.40)
                        .opacity(0.38)
                }
                .allowsHitTesting(false)

                LinearGradient(colors: [Color(red: 0.063, green: 0.067, blue: 0.078).opacity(0.48), .clear],
                               startPoint: .leading, endPoint: .trailing)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
    }
}

// Original feathered-serpent artwork inspired by the Mexica tradition of Quetzalcóatl.
// A ceremonial portrait of the feathered serpent, shown in profile.
// A simplified feathered-serpent mark, drawn for clarity at icon size.
// A single-ink, geometric feathered-serpent glyph.
// A monochrome jade glyph with carved feather and serpent details.
// A single-ink, carved feathered-serpent emblem.
private struct MexicaSerpentEmblem: View {
    static let jade = Color(red: 0.53, green: 0.87, blue: 0.72)

    var body: some View {
        Canvas { context, size in
            var art = context
            let scale = min(size.width, size.height) / 100
            art.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
            art.scaleBy(x: scale, y: scale)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
            }
            func line(_ path: Path, _ width: CGFloat = 2, opacity: Double = 1) {
                art.stroke(path, with: .color(Self.jade.opacity(opacity)),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func wash(_ path: Path, _ opacity: Double) {
                art.fill(path, with: .color(Self.jade.opacity(opacity)))
            }
            func polygon(_ points: [CGPoint]) -> Path {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                    path.closeSubpath()
                }
            }
            func radial(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
                p(50 + cos(angle) * radius, 50 + sin(angle) * radius)
            }
            func feather(_ angle: CGFloat, inner: CGFloat, outer: CGFloat, spread: CGFloat) -> Path {
                Path { path in
                    path.move(to: radial(angle, inner))
                    path.addQuadCurve(to: radial(angle, outer), control: radial(angle - spread, (inner + outer) / 2 + 3))
                    path.addQuadCurve(to: radial(angle, inner), control: radial(angle + spread, (inner + outer) / 2 + 3))
                    path.closeSubpath()
                }
            }

            // Layered quetzal feathers with engraved shafts and barbs.
            for i in 0..<8 {
                let angle = CGFloat(i) * .pi / 4 - .pi / 2
                let outer = feather(angle, inner: 25, outer: 47, spread: 0.43)
                wash(outer, 0.08)
                line(outer, 2.8)
                line(feather(angle, inner: 29, outer: 43, spread: 0.29), 1.8)
                line(Path { path in
                    path.move(to: radial(angle, 29)); path.addLine(to: radial(angle, 42))
                }, 1.6)
                for radius in [33.0, 37.0] as [CGFloat] {
                    line(Path { path in
                        path.move(to: radial(angle - 0.11, radius + 1.8))
                        path.addLine(to: radial(angle, radius))
                        path.addLine(to: radial(angle + 0.11, radius + 1.8))
                    }, 1.1, opacity: 0.72)
                }
                let between = angle + .pi / 8
                line(polygon([radial(between, 30), radial(between - 0.08, 36),
                              radial(between, 39), radial(between + 0.08, 36)]), 1.4)
            }

            // Broad carved face, with a tiered crown and scalloped forehead.
            let face = polygon([p(28, 40), p(30, 34), p(36, 31), p(43, 29), p(50, 28),
                                p(57, 29), p(64, 31), p(70, 34), p(72, 40),
                                p(70, 57), p(66, 64), p(64, 73), p(59, 77),
                                p(41, 77), p(36, 73), p(34, 64), p(30, 57)])
            art.fill(face, with: .color(Color(red: 0.09, green: 0.18, blue: 0.16)))
            line(face, 3)
            line(Path { path in
                path.move(to: p(30, 37))
                path.addQuadCurve(to: p(50, 30), control: p(40, 30))
                path.addQuadCurve(to: p(70, 37), control: p(60, 30))
                path.move(to: p(34, 38))
                path.addQuadCurve(to: p(50, 33), control: p(42, 33))
                path.addQuadCurve(to: p(66, 38), control: p(58, 33))
            }, 1.6)
            for x in [39.0, 44.5, 50, 55.5, 61] as [CGFloat] {
                line(Path { path in
                    path.move(to: p(x - 2.7, 37))
                    path.addQuadCurve(to: p(x + 2.7, 37), control: p(x, 32.8))
                }, 1.35)
            }

            // Paired eyes, stepped brows and cheek panels.
            for side in [-1.0, 1.0] as [CGFloat] {
                func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(50 + side * x, y) }
                line(polygon([q(4, 42), q(7, 39), q(15, 38), q(20, 42),
                              q(19, 51), q(15, 54), q(7, 53), q(4, 49)]), 1.9)
                let eyeX = 50 + side * 12
                line(oval(eyeX - 4.1, 41, 8.2, 8.2), 2.2)
                wash(oval(eyeX - 1.8, 43.3, 3.6, 3.6), 1)
                line(Path { path in
                    path.move(to: q(18, 40)); path.addLine(to: q(15, 36))
                    path.addLine(to: q(8, 36)); path.addLine(to: q(5, 39))
                    path.move(to: q(19, 53)); path.addLine(to: q(16, 57))
                    path.addLine(to: q(11, 57)); path.addLine(to: q(8, 60))
                }, 1.7)
                line(polygon([q(19, 54), q(16, 59), q(16, 66), q(11, 69),
                              q(8, 67), q(8, 59), q(12, 57)]), 1.7)
                line(Path { path in
                    path.move(to: q(13, 61)); path.addLine(to: q(13, 65)); path.addLine(to: q(11, 66))
                    path.move(to: q(22, 46)); path.addLine(to: q(24, 49))
                    path.addLine(to: q(22, 53))
                }, 1.4)
            }

            // Stepped snout and jaw, with two carved fangs.
            line(polygon([p(45, 40), p(55, 40), p(58, 46), p(58, 53),
                          p(55, 56), p(45, 56), p(42, 53), p(42, 46)]), 2)
            line(Path { path in
                path.move(to: p(45, 49)); path.addLine(to: p(48, 49)); path.addLine(to: p(48, 52))
                path.move(to: p(55, 49)); path.addLine(to: p(52, 49)); path.addLine(to: p(52, 52))
                path.move(to: p(43, 57)); path.addLine(to: p(43, 61))
                path.addLine(to: p(57, 61)); path.addLine(to: p(57, 57))
                path.move(to: p(40, 68)); path.addLine(to: p(43, 72))
                path.addLine(to: p(57, 72)); path.addLine(to: p(60, 68))
                path.move(to: p(46, 65)); path.addLine(to: p(54, 65))
            }, 1.8)
            line(polygon([p(40, 60), p(45, 60), p(43, 67)]), 1.6)
            line(polygon([p(55, 60), p(60, 60), p(57, 67)]), 1.6)
            line(polygon([p(50, 68), p(52, 70), p(50, 72), p(48, 70)]), 1.3)
        }
        .accessibilityHidden(true)
    }
}

// Stepped geometric bands inspired by Mexica decorative motifs.
private struct MexicaGlyphPattern: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 26
            for row in 0..<Int(ceil(size.height / step) + 1) {
                for column in 0..<Int(ceil(size.width / step) + 1) {
                    let x = CGFloat(column) * step + (row.isMultiple(of: 2) ? 0 : step / 2)
                    let y = CGFloat(row) * step
                    let motif = Path { path in
                        path.move(to: CGPoint(x: x, y: y + 12))
                        for (dx, dy) in [(5.0, 12.0), (5, 7), (10, 7), (10, 2), (16, 2),
                                         (16, 7), (21, 7), (21, 12), (26, 12)] as [(CGFloat, CGFloat)] {
                            path.addLine(to: CGPoint(x: x + dx, y: y + dy))
                        }
                        path.move(to: CGPoint(x: x + 7, y: y + 18))
                        path.addLine(to: CGPoint(x: x + 13, y: y + 22))
                        path.addLine(to: CGPoint(x: x + 19, y: y + 18))
                    }
                    context.stroke(motif, with: .color(MexicaSerpentEmblem.jade.opacity(0.22)), lineWidth: 0.9)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct FeedDiscoveryDetail: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("community.comments.v1") private var commentsData = Data()
    @AppStorage("userProfile.name") private var profileName = ""
    let post: FeedPost
    let likes: Int
    let isLiked: Bool
    let existing: CulturalMemory?
    let onLike: () -> Void
    let onRecordExperience: (CulturalMemory) -> Void
    @State private var draft = ""
    @State private var recording = false
    @State private var localLike: (liked: Bool, count: Int)?
    @State private var savedExperience: CulturalMemory?
    @State private var moderationIssue: String?
    @FocusState private var composing: Bool

    private var commentsByPost: [String: [CommunityComment]] {
        (try? JSONDecoder().decode([String: [CommunityComment]].self, from: commentsData)) ?? [:]
    }
    private var comments: [CommunityComment] { commentsByPost[post.id, default: []] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    cover.frame(height: 230).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Text(post.kind.title.uppercased())
                        .font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(AppColors.oro)
                    Text(post.title).font(.system(size: 30, weight: .semibold, design: .serif))
                        .foregroundStyle(AppColors.tinta)
                    if !post.location.isEmpty {
                        Label(post.location, systemImage: "mappin.and.ellipse")
                            .font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.65))
                    }
                    Text(post.details).font(.body).foregroundStyle(AppColors.tinta.opacity(0.83))
                    Text("Por \(post.author)").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button {
                            let current = localLike ?? (liked: isLiked, count: max(0, likes))
                            localLike = (liked: !current.liked, count: max(0, current.count + (current.liked ? -1 : 1)))
                            onLike()
                        } label: {
                            let current = localLike ?? (liked: isLiked, count: max(0, likes))
                            Label("Me gusta · \(current.count)", systemImage: current.liked ? "heart.fill" : "heart")
                                .foregroundStyle(current.liked ? AppColors.chile : AppColors.verde)
                        }
                        .accessibilityLabel((localLike?.liked ?? isLiked) ? "Quitar me gusta" : "Me gusta")
                        Button { recording = true } label: {
                            Label((savedExperience ?? existing) == nil ? "Valorar" : "Editar nota", systemImage: "star")
                        }
                        .tint(AppColors.oro)
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline.weight(.semibold))
                    Divider()
                    Text("Comentarios · \(comments.count)")
                        .font(.title3.weight(.semibold)).foregroundStyle(AppColors.tinta)
                    if comments.isEmpty {
                        Text("Comparte una recomendación o una pregunta sobre esta historia.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(comments) { comment in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(comment.author).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(comment.createdAt, style: .relative).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(comment.message).font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.8))
                        }
                        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17))
                    }
                }
                .padding(18).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    TextField("Añade un comentario…", text: $draft, axis: .vertical)
                        .lineLimit(1...4).focused($composing)
                        .padding(12).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                            .foregroundStyle(AppColors.verde)
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Enviar comentario")
                }
                .padding(12).background(.regularMaterial)
            }
            .navigationTitle("Historia cultural").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .sheet(isPresented: $recording) {
                ExperienceRatingSheet(post: post, existing: savedExperience ?? existing) { memory in
                    savedExperience = memory
                    onRecordExperience(memory)
                }
            }
            .alert("Revisión del comentario", isPresented: Binding(
                get: { moderationIssue != nil }, set: { if !$0 { moderationIssue = nil } }
            )) {
                Button("Aceptar", role: .cancel) { moderationIssue = nil }
            } message: { Text(moderationIssue ?? "") }
        }
        .tint(AppColors.verde)
    }

    private func send() {
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        if let issue = ContributionModeration.textIssue(in: [message]) {
            moderationIssue = issue
            return
        }
        var updated = commentsByPost
        let author = profileName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated[post.id, default: []].append(CommunityComment(author: author.isEmpty ? "Colaborador" : author, message: message))
        if let data = try? JSONEncoder().encode(updated) {
            commentsData = data
            draft = ""
            composing = false
        }
    }

    @ViewBuilder private var cover: some View {
        if let data = post.photoData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(maxWidth: .infinity).clipped()
        } else if let name = post.imageName {
            Image(name).resizable().scaledToFill().frame(maxWidth: .infinity).clipped()
        } else {
            Rectangle().fill(post.kind.accentColor.gradient)
                .overlay(CulturalCategoryIllustration(kind: post.kind, size: 85))
        }
    }
}
