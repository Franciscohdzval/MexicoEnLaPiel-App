import SwiftUI
import UIKit
import CoreLocation
import PhotosUI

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
    let rating: Double?
    var id: String { post.id }
}

struct FeedView: View {
    let posts: [FeedPost]
    let pendingPosts: [FeedPost]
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
            guard selectedKind == nil || post.kind == selectedKind,
                  selectedSmartFilter == nil || post.matchesSmartFilter(selectedSmartFilter ?? "") else { return nil }
            let closest = post.mapLocations.compactMap { place -> (CulturalPlace, CLLocationDistance)? in
                guard !place.isApproximateCoverage else { return nil }
                let coordinate = place.coordinate
                let distance = location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
                return distance <= nearbyRadius * 1000 ? (place, distance) : nil
            }.min { $0.1 < $1.1 }
            guard let (place, distance) = closest else { return nil }
            let rating = post.communityRating(at: place)?.average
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
        guard let selectedKind else { return [] }
        return CulturalKeyword.choices(for: selectedKind).map(\.title)
    }

    private var visiblePendingPosts: [FeedPost] {
        pendingPosts.filter { selectedKind == nil || $0.kind == selectedKind }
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
                            if !visiblePendingPosts.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Label("Tus historias en revisión", systemImage: "clock")
                                        .font(.headline)
                                        .foregroundStyle(AppColors.tinta)
                                    Text("Solo tú puedes verlas aquí. La comunidad las verá cuando se aprueben.")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    ForEach(visiblePendingPosts) { post in
                                        PendingPublicationPreview(post: post, onOpenProfile: onOpenProfile)
                                    }
                                }
                                .padding(.horizontal, 18)
                            }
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
            .refreshable { await RemoteCommunity.shared.refresh() }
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
                Text("Ordenadas por \(nearbyOrder.rawValue.lowercased()). Las notas son de experiencias aprobadas.")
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
                                        Label("\(rating.formatted(.number.precision(.fractionLength(1))))/5 · comunidad", systemImage: "star.fill")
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
                    .foregroundStyle(HomeHeritageBackdrop.azul)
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
                .strokeBorder(LinearGradient(colors: [HomeHeritageBackdrop.azul.opacity(0.55), .white.opacity(0.06)],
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
                    Circle().strokeBorder(AgaveEmblem.jade.opacity(0.45), lineWidth: 1)
                    AgaveEmblem()
                        .padding(7)
                }
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)
            }
            .padding(17)
            .background {
                ZStack(alignment: .trailing) {
                    LinearGradient(colors: [Color(red: 0.10, green: 0.16, blue: 0.27),
                                            Color(red: 0.15, green: 0.27, blue: 0.49),
                                            Color(red: 0.12, green: 0.15, blue: 0.21)],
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
                    .strokeBorder(LinearGradient(colors: [AgaveEmblem.jade.opacity(0.5), .white.opacity(0.08)],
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
                CulturalCategoryIllustration(kind: kind, size: 23, selected: isSelected)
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
                Image(systemName: isSelected ? "checkmark" : CulturalKeyword.symbol(for: title))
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

    private var isBundledMole: Bool { post.id == "mole-poblano" && post.imageName != nil && post.photoData == nil }

    var body: some View {
        if isBundledMole {
            fittedMoleCard
        } else {
            overlayCard
        }
    }

    private var fittedMoleCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpenDetail) {
                Image(post.imageName ?? "RecipeCover")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Mole poblano servido con arroz")
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    CulturalCategoryIcon(kind: post.kind, size: 16)
                    Text(post.sponsored ? "PATROCINADO" : "HISTORIA DESTACADA")
                        .font(.system(size: 9, weight: .bold)).tracking(1.3)
                }
                .foregroundStyle(AppColors.oro)
                Button(action: onOpenDetail) {
                    Text(post.title)
                        .font(.system(size: 31, weight: .semibold, design: .serif))
                        .tracking(-0.8).foregroundStyle(AppColors.tinta)
                        .multilineTextAlignment(.leading)
                }.buttonStyle(.plain)
                Label(post.location.isEmpty ? post.kind.title : post.location, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.65))
                Button(action: onOpenAuthor) {
                    Label(post.author, systemImage: "person.crop.circle")
                        .font(.caption.weight(.semibold)).foregroundStyle(AppColors.tinta.opacity(0.8))
                }.buttonStyle(.plain)
                if !post.tags.isEmpty {
                    KeywordStrip(tags: post.tags)
                }
                HStack(spacing: 16) {
                    Button(action: onLike) {
                        Label("\(likeCount)", systemImage: isLiked ? "heart.fill" : "heart")
                    }
                    .accessibilityLabel(isLiked ? "Quitar me gusta" : "Me gusta")
                    Button(action: onOpenDetail) {
                        Label("Comentar", systemImage: "bubble.left")
                    }
                    Button(action: onRecord) {
                        Image(systemName: isInJournal ? "checkmark.circle" : "plus.circle")
                    }
                    .accessibilityLabel(isInJournal ? "Editar experiencia registrada" : "Registrar experiencia")
                    Spacer()
                    Button(action: onOpenMap) { Image(systemName: "map") }
                        .accessibilityLabel("Abrir el mapa")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.verde)
                .buttonStyle(.plain)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.superficie)
        }
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 27, style: .continuous).stroke(AppColors.linea.opacity(0.48), lineWidth: 1))
        .shadow(color: AppColors.verde.opacity(0.14), radius: 22, y: 12)
    }

    private var overlayCard: some View {
        VStack(alignment: .leading, spacing: 0) {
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
                    Text(post.sponsored ? "PATROCINADO" : "HISTORIA DESTACADA").font(.system(size: 9, weight: .bold)).tracking(1.3)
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
        .frame(height: 320).clipped()
        if !post.tags.isEmpty {
            KeywordStrip(tags: post.tags)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppColors.superficie)
        }
        }
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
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

// Wrap classifiers so every label remains visible on narrow screens.
private struct KeywordWrapLayout: Layout {
    var spacing: CGFloat = 6

    private func arrange(subviews: Subviews, width: CGFloat) -> (CGSize, [CGPoint]) {
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), positions)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews: subviews, width: proposal.width ?? .greatestFiniteMagnitude).0
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = arrange(subviews: subviews, width: bounds.width).1
        for (index, subview) in subviews.enumerated() {
            let point = positions[index]
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                          anchor: .topLeading, proposal: .unspecified)
        }
    }
}

private struct KeywordStrip: View {
    let tags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("CLASIFICADORES")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(AppColors.tinta.opacity(0.55))
            KeywordWrapLayout {
                ForEach(tags, id: \.self) { tag in
                    Label(tag, systemImage: CulturalKeyword.symbol(for: tag))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColors.tinta.opacity(0.88))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(AppColors.superficieElevada, in: Capsule())
                        .overlay(Capsule().strokeBorder(AppColors.linea.opacity(0.45), lineWidth: 1))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct PendingPublicationPreview: View {
    let post: FeedPost
    let onOpenProfile: () -> Void

    var body: some View {
        Button(action: onOpenProfile) {
            HStack(spacing: 14) {
                if let data = post.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable().scaledToFill()
                        .frame(width: 76, height: 76).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                } else {
                    CulturalCategoryIcon(kind: post.kind, size: 32)
                        .frame(width: 76, height: 76)
                        .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 14))
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(post.title).font(.headline).foregroundStyle(AppColors.tinta)
                    Label("Pendiente de revisión", systemImage: "clock")
                        .font(.caption.weight(.semibold)).foregroundStyle(AppColors.oro)
                    Text("Ver en mi perfil").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre tu perfil para ver esta publicación pendiente")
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
                    Text(post.sponsored ? "PATROCINADO · " + post.kind.singularTitle.uppercased() : post.kind.singularTitle.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1.3).foregroundStyle(.white.opacity(0.86))
                    Text(post.title).font(.system(size: 23, weight: .semibold, design: .serif)).tracking(-0.45).foregroundStyle(.white)
                }.padding(16)
            }
            .frame(height: isBundledMole ? nil : 220).clipped()
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpenDetail)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Abrir \(post.title)")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button(action: onOpenAuthor) {
                        HStack(spacing: 8) {
                            if let owner = post.ownerID, !owner.hasPrefix("local-") {
                                RemoteAvatarView(id: owner, preset: post.authorAvatarPreset, version: post.authorAvatarVersion,
                                                 name: post.author, size: 29)
                            } else {
                                ProfileAvatar(name: post.author, data: nil, size: 29)
                            }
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
                if post.publicationStatus == "pending" {
                    Label("Pendiente de revisión", systemImage: "clock").font(.caption.weight(.semibold)).foregroundStyle(AppColors.oro)
                } else if post.publicationStatus == "rejected" {
                    Label("Publicación rechazada", systemImage: "exclamationmark.circle").font(.caption.weight(.semibold)).foregroundStyle(.red)
                } else if post.publicationStatus == "local" {
                    Text("Solo en este dispositivo").font(.caption).foregroundStyle(.secondary)
                }
                if post.sponsored, let url = URL(string: post.sponsorURL ?? ""), url.scheme == "https" {
                    Link("Sitio del lugar", destination: url).font(.caption.weight(.semibold))
                }
                Text(post.details).onTapGesture(perform: onOpenDetail).font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.69)).lineSpacing(3).lineLimit(3)
                if !post.tags.isEmpty {
                    KeywordStrip(tags: post.tags)
                }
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

    private var isBundledMole: Bool { post.id == "mole-poblano" && post.imageName != nil && post.photoData == nil }

    @ViewBuilder private var cover: some View {
        if isBundledMole {
            Image(post.imageName ?? "RecipeCover").resizable().scaledToFit().frame(maxWidth: .infinity)
        } else if let data = post.photoData, let image = UIImage(data: data) {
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
    static let azul = AppColors.talavera

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.075, green: 0.080, blue: 0.110),
                             Color(red: 0.10, green: 0.19, blue: 0.34),
                             Color(red: 0.09, green: 0.11, blue: 0.16)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(colors: [AppColors.talaveraFondo.opacity(0.36), .clear],
                               center: .topTrailing, startRadius: 4, endRadius: 230)

                Canvas { context, size in
                    let origin = CGPoint(x: size.width + 4, y: size.height * 0.63)
                    for index in 0..<12 {
                        let radius = CGFloat(24 + index * 13)
                        let d = radius * 2
                        let arc = Path(ellipseIn: CGRect(x: origin.x - radius, y: origin.y - radius,
                                                         width: d, height: d))
                        context.stroke(arc, with: .color(Self.azul.opacity(0.16)), lineWidth: 0.8)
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
                        context.stroke(fret, with: .color(Self.azul.opacity(0.20)), lineWidth: 1)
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
// A sculpted blue-agave rosette, drawn as a single-ink botanical mark.
struct AgaveEmblem: View {
    static let jade = Color(red: 0.53, green: 0.87, blue: 0.72)
    private static let shadow = Color(red: 0.09, green: 0.18, blue: 0.16)

    var body: some View {
        Canvas { context, size in
            var art = context
            let scale = min(size.width, size.height) / 100
            art.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
            art.scaleBy(x: scale, y: scale)

            func leaf(base: CGPoint, tip: CGPoint, width: CGFloat, bend: CGFloat, tone: Double) {
                let dx = tip.x - base.x
                let dy = tip.y - base.y
                let length = max(1, hypot(dx, dy))
                let nx = -dy / length
                let ny = dx / length
                func point(_ t: CGFloat, _ offset: CGFloat) -> CGPoint {
                    CGPoint(x: base.x + dx * t + nx * offset, y: base.y + dy * t + ny * offset)
                }
                let blade = Path { path in
                    path.move(to: base)
                    path.addCurve(to: tip, control1: point(0.20, width + bend),
                                  control2: point(0.64, width * 0.65 + bend))
                    path.addCurve(to: base, control1: point(0.66, -width * 0.65 + bend),
                                  control2: point(0.22, -width + bend))
                    path.closeSubpath()
                }
                // A dark edge separates overlapping leaves at small sizes.
                art.stroke(blade, with: .color(Self.shadow),
                           style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                art.fill(blade, with: .color(Self.jade.opacity(tone)))
                let vein = Path { path in
                    path.move(to: point(0.12, 0))
                    path.addQuadCurve(to: point(0.88, 0), control: point(0.52, bend * 0.8))
                    path.addQuadCurve(to: point(0.12, 0), control: point(0.50, bend * 0.8 + 1.8))
                    path.closeSubpath()
                }
                art.fill(vein, with: .color(Self.shadow.opacity(0.85)))
            }

            let base = CGPoint(x: 50, y: 87)
            let back: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (5, 48, 10, -3), (95, 48, 10, 3),
                (15, 27, 11, -3), (85, 27, 11, 3),
                (31, 12, 11, -2), (69, 12, 11, 2),
                (50, 5, 11, 0)
            ]
            for (x, y, width, bend) in back {
                leaf(base: base, tip: CGPoint(x: x, y: y), width: width, bend: bend, tone: 0.72)
            }
            let front: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (12, 64, 10, -2), (88, 64, 10, 2),
                (28, 43, 11, -2), (72, 43, 11, 2),
                (50, 29, 10, 0)
            ]
            for (x, y, width, bend) in front {
                leaf(base: base, tip: CGPoint(x: x, y: y), width: width, bend: bend, tone: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

// Stepped geometric bands inspired by Mexica decorative motifs.
struct MexicaGlyphPattern: View {
    var ink: Color = AgaveEmblem.jade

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
                    context.stroke(motif, with: .color(ink.opacity(0.22)), lineWidth: 0.9)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct FeedDiscoveryDetail: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var community = RemoteCommunity.shared
    @State private var showingAccount = false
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
    @State private var sharingExperience = false
    @State private var savedExperience: CulturalMemory?
    @State private var moderationIssue: String?
    @State private var remoteComments: [CommunityComment] = []
    @State private var reporting = false
    @State private var blocking = false
    @State private var deleting = false
    @State private var reportingCommentID: String?
    @FocusState private var composing: Bool

    private var commentsByPost: [String: [CommunityComment]] {
        (try? JSONDecoder().decode([String: [CommunityComment]].self, from: commentsData)) ?? [:]
    }
    private var comments: [CommunityComment] { post.id.hasPrefix("local-") ? commentsByPost[post.id, default: []] : remoteComments }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    cover.frame(height: post.isEditorialRegional && post.imageName != nil ? nil : 230).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    if let credit = post.photoCredit {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Foto de referencia · " + credit.author).font(.caption)
                            HStack {
                                if let url = URL(string: credit.source) { Link("Fuente de la foto", destination: url) }
                                if let url = URL(string: credit.licenseURL) { Link(credit.license, destination: url) }
                            }
                            .font(.caption.weight(.medium))
                            Text(credit.changes).font(.caption2).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(AppColors.tinta.opacity(0.7))
                    }
                    Text(post.kind.title.uppercased())
                        .font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(AppColors.oro)
                    Text(post.title).font(.system(size: 30, weight: .semibold, design: .serif))
                        .foregroundStyle(AppColors.tinta)
                    if !post.location.isEmpty {
                        Label(post.location, systemImage: "mappin.and.ellipse")
                            .font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.65))
                    }
                    CulturalStorySections(kind: post.kind, history: post.details, preparation: post.preparation)
                    if let attribution = post.communityAttribution, !attribution.isEmpty {
                        Label("Atribución · " + attribution, systemImage: "person.2")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let reference = post.sourceReference, !reference.isEmpty {
                        Text("Fuente · " + reference).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !post.sources.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Fuentes y contexto", systemImage: "book.closed").font(.headline)
                            ForEach(post.sources, id: \.url) { source in
                                if let url = URL(string: source.url), url.scheme == "https" {
                                    Link(source.title, destination: url).font(.subheadline)
                                }
                            }
                        }
                    }
                    if post.isEditorialRegional && !post.mapLocations.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Tradiciones regionales", systemImage: "map")
                                .font(.headline)
                            Text(post.mapLocations.map(\.region).joined(separator: " · "))
                                .font(.subheadline)
                            Text("Asociaciones culturales aproximadas. Un platillo puede tener varias tradiciones y consumirse en otros estados.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
                    }
                    if let score = post.communityRating {
                        Label("\(score.average.formatted(.number.precision(.fractionLength(1))))/5 · \(score.count) valoraciones de la comunidad", systemImage: "star.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.oro)
                    }
                    Text("Por \(post.author)").font(.caption).foregroundStyle(.secondary)
                    if post.sponsored, let url = URL(string: post.sponsorURL ?? ""), url.scheme == "https" {
                        Label("Patrocinado", systemImage: "megaphone").font(.caption)
                        Link("Sitio del lugar", destination: url)
                    }
                    HStack(spacing: 12) {
                        Button {
                            if community.user == nil { showingAccount = true } else { onLike() }
                        } label: {
                            Label("Me gusta · \(max(0, likes))", systemImage: isLiked ? "heart.fill" : "heart")
                                .foregroundStyle(isLiked ? AppColors.chile : AppColors.verde)
                        }
                        .accessibilityLabel(isLiked ? "Quitar me gusta" : "Me gusta")
                        Button { if community.user == nil { showingAccount = true } else { recording = true } } label: {
                            Label((savedExperience ?? existing) == nil ? "Valorar" : "Editar nota", systemImage: "star")
                        }
                        .tint(AppColors.oro)
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline.weight(.semibold))
                    if !post.id.hasPrefix("local-") {
                        SharedExperienceGallery(postID: post.id)
                        if post.publicationStatus == "published" {
                            Button { if community.user == nil { showingAccount = true } else { sharingExperience = true } } label: {
                                Label("Compartir una experiencia", systemImage: "plus.circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AppColors.talaveraFondo)
                        }
                    }
                    if !post.sampleComments.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Experiencias de ejemplo").font(.title3.weight(.semibold))
                            Text("Personas y comentarios ficticios para mostrar cómo funciona la comunidad.")
                                .font(.caption).foregroundStyle(.secondary)
                            if let photo = post.samplePhoto {
                                Image(photo.imageName).resizable().scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                Text("Foto adicional de referencia · " + photo.credit.author)
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    if let url = URL(string: photo.credit.source) { Link("Fuente de la foto", destination: url) }
                                    if let url = URL(string: photo.credit.licenseURL) { Link(photo.credit.license, destination: url) }
                                }.font(.caption.weight(.medium))
                            }
                            ForEach(post.sampleComments) { sample in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(sample.author).font(.subheadline.weight(.semibold))
                                    Label(sample.location, systemImage: "mappin.and.ellipse")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(sample.message).font(.subheadline)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(13).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
                            }
                        }
                    }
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
                        .contextMenu {
                            if !post.id.hasPrefix("local-") {
                                Button("Denunciar comentario", systemImage: "flag") { reportingCommentID = comment.id }
                            }
                        }
                    }
                }
                .padding(18).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if community.user == nil {
                    Button { showingAccount = true } label: {
                        Label("Entrar para comentar", systemImage: "person.crop.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(12).background(.regularMaterial)
                } else {
                VStack(alignment: .leading, spacing: 8) {
                    ModerationNotice(fields: [draft])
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
                }
                .padding(12).background(.regularMaterial)
                }
            }
            .navigationTitle("Historia cultural").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                if !post.id.hasPrefix("local-") && community.user != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Denunciar publicación", systemImage: "flag") { reporting = true }
                            if post.ownerID == RemoteCommunity.shared.user?.id && post.ownerID != nil {
                                Button("Eliminar mi publicación", systemImage: "trash", role: .destructive) { deleting = true }
                            } else if post.ownerID != nil {
                                Button("Bloquear autor", systemImage: "person.crop.circle.badge.xmark", role: .destructive) { blocking = true }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                }
            }
            .confirmationDialog("Denunciar comentario", isPresented: Binding(
                get: { reportingCommentID != nil }, set: { if !$0 { reportingCommentID = nil } }
            )) {
                ForEach(["Contenido ofensivo", "Acoso", "Otro"], id: \.self) { reason in
                    Button(reason) {
                        if let id = reportingCommentID {
                            Task {
                                do { try await RemoteCommunity.shared.reportComment(id, reason: reason); moderationIssue = "Denuncia enviada para revisión." }
                                catch { moderationIssue = error.localizedDescription }
                            }
                        }
                        reportingCommentID = nil
                    }
                }
                Button("Cancelar", role: .cancel) { reportingCommentID = nil }
            }
            .confirmationDialog("Motivo de la denuncia", isPresented: $reporting) {
                ForEach(["Contenido ofensivo", "Información incorrecta", "Foto inapropiada", "Otro"], id: \.self) { reason in
                    Button(reason) {
                        Task {
                            do { try await RemoteCommunity.shared.report(post.id, reason: reason); moderationIssue = "Denuncia enviada para revisión." }
                            catch { moderationIssue = error.localizedDescription }
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("¿Eliminar definitivamente esta publicación?", isPresented: $deleting) {
                Button("Eliminar", role: .destructive) {
                    Task {
                        do { try await RemoteCommunity.shared.deletePost(post.id); dismiss() }
                        catch { moderationIssue = error.localizedDescription }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("¿Bloquear a este autor?", isPresented: $blocking) {
                Button("Bloquear", role: .destructive) {
                    if let id = post.ownerID {
                        Task {
                            do { try await RemoteCommunity.shared.block(id); dismiss() }
                            catch { moderationIssue = error.localizedDescription }
                        }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .task {
                if !post.id.hasPrefix("local-") {
                    do { remoteComments = try await RemoteCommunity.shared.loadComments(post.id) }
                    catch { moderationIssue = error.localizedDescription }
                }
            }
            .sheet(isPresented: $showingAccount) {
                NavigationStack {
                    RemoteAccountView(onAuthenticated: { showingAccount = false })
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { showingAccount = false } } }
                }
            }
            .sheet(isPresented: $sharingExperience) {
                SharedExperienceComposer(post: post) { await RemoteCommunity.shared.refresh() }
            }
            .sheet(isPresented: $recording) {
                ExperienceRatingSheet(post: post, existing: savedExperience ?? existing) { memory in
                    savedExperience = memory
                    onRecordExperience(memory)
                }
            }
            .alert("Comunidad", isPresented: Binding(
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
        if !post.id.hasPrefix("local-") {
            Task {
                do {
                    remoteComments = try await RemoteCommunity.shared.comment(post.id, message: message)
                    draft = ""
                    composing = false
                } catch { moderationIssue = error.localizedDescription }
            }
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
        if post.isEditorialRegional, let name = post.imageName {
            Image(name).resizable().scaledToFit().frame(maxWidth: .infinity)
        } else if let data = post.photoData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().frame(maxWidth: .infinity).clipped()
        } else if let name = post.imageName {
            Image(name).resizable().scaledToFill().frame(maxWidth: .infinity).clipped()
        } else {
            Rectangle().fill(post.kind.accentColor.gradient)
                .overlay(CulturalCategoryIllustration(kind: post.kind, size: 85))
        }
    }
}

private struct SharedExperienceGallery: View {
    let postID: String
    @State private var entries: [SharedExperience] = []
    @State private var error: String?

    private func load() async {
        do { entries = try await RemoteCommunity.shared.experiences(postID); error = nil }
        catch { self.error = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !entries.isEmpty || error != nil {
                Text("Experiencias de la comunidad").font(.title3.weight(.semibold))
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.secondary)
                Button("Reintentar") { Task { await load() } }
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    if entry.is_origin == true {
                        Label("Origen propuesto", systemImage: "map").font(.caption.weight(.semibold))
                            .foregroundStyle(AppColors.oro)
                    }
                    if entry.has_photo { SharedExperiencePhoto(id: entry.id) }
                    HStack {
                        Text(entry.author).font(.subheadline.weight(.semibold))
                        Spacer()
                        if let rating = entry.rating { Label("\(rating)/5", systemImage: "star.fill").foregroundStyle(AppColors.oro) }
                    }
                    if let location = entry.location {
                        Label(location.displayName, systemImage: "mappin.and.ellipse").font(.caption)
                    }
                    if !entry.message.isEmpty { Text(entry.message).font(.subheadline) }
                    if entry.status != "published" {
                        Text(entry.status == "pending" ? "En revisión · solo tú" : "No aprobada · solo tú")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .task(id: postID) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .sharedExperienceSubmitted)) { _ in
            Task { await load() }
        }
    }
}

private struct SharedExperiencePhoto: View {
    let id: String
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else if failed {
                Label("Foto no disponible", systemImage: "photo").font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: id) {
            do {
                let data = try await RemoteCommunity.shared.experienceImage(id)
                image = UIImage(data: data)
                failed = image == nil
            } catch { failed = true }
        }
    }
}

extension Notification.Name {
    static let sharedExperienceSubmitted = Notification.Name("sharedExperienceSubmitted")
}

private struct SharedExperienceComposer: View {
    @Environment(\.dismiss) private var dismiss
    let post: FeedPost
    let onSubmitted: () async -> Void
    @State private var selected: [PhotosPickerItem] = []
    @State private var photos: [Data] = []
    @State private var message = ""
    @State private var rating = 0
    @State private var location: CulturalPlace?
    @State private var choosingLocation = false
    @State private var loading = false
    @State private var sending = false
    @State private var error: String?

    private var valid: Bool {
        !photos.isEmpty || !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || rating > 0 || location != nil
    }

    private func loadPhotos() async {
        loading = true
        defer { loading = false }
        var result: [Data] = []
        do {
            for item in selected {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { throw PhotoError.invalid }
                let size = image.size
                let scale = min(1, 1600 / max(size.width, size.height))
                let target = CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: target))
                }
                guard let jpeg = rendered.jpegData(compressionQuality: 0.82) else { throw PhotoError.invalid }
                if let issue = ContributionModeration.imageIssue(in: jpeg) {
                    error = issue
                    photos = []
                    return
                }
                result.append(jpeg)
            }
            photos = result
            error = nil
        } catch { photos = []; self.error = "No se pudo leer una de las fotos." }
    }

    private enum PhotoError: Error { case invalid }

    private func submit() async {
        guard RemoteCommunity.shared.user != nil else { error = "Inicia sesión para compartir."; return }
        if let issue = ContributionModeration.textIssue(in: [message]) { error = issue; return }
        sending = true
        defer { sending = false }
        do {
            if photos.isEmpty {
                try await RemoteCommunity.shared.addExperience(post.id, message: message, rating: rating == 0 ? nil : rating,
                                                               location: location, photo: nil)
            } else {
                while let photo = photos.first {
                    try await RemoteCommunity.shared.addExperience(post.id, message: message, rating: rating == 0 ? nil : rating,
                                                                   location: location, photo: photo)
                    photos.removeFirst()
                    message = ""
                    rating = 0
                    location = nil
                }
            }
            await onSubmitted()
            NotificationCenter.default.post(name: .sharedExperienceSubmitted, object: nil)
            dismiss()
        } catch {
            await onSubmitted()
            NotificationCenter.default.post(name: .sharedExperienceSubmitted, object: nil)
            self.error = error.localizedDescription
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(post.title).font(.headline)
                    Text("Añade tus fotos o una experiencia a esta publicación existente.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("Fotos") {
                    PhotosPicker(selection: $selected, maxSelectionCount: 4, matching: .images) {
                        Label("Elegir hasta 4 fotos", systemImage: "photo.on.rectangle")
                    }
                    .disabled(sending)
                    if loading { ProgressView("Preparando fotos…") }
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(Array(photos.enumerated()), id: \.offset) { _, data in
                                if let image = UIImage(data: data) {
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: 76, height: 76).clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                    }
                }
                if post.kind != .place {
                    Section("Dónde lo probaste") {
                        Button { choosingLocation = true } label: {
                            Label(location?.displayName ?? "Añadir ubicación", systemImage: "mappin.and.ellipse")
                        }
                        if location != nil { Button("Quitar ubicación", role: .destructive) { location = nil } }
                    }
                }
                Section("Tu experiencia") {
                    HStack {
                        ForEach(1...5, id: \.self) { value in
                            Button { rating = rating == value ? 0 : value } label: {
                                Image(systemName: value <= rating ? "star.fill" : "star")
                                    .foregroundStyle(AppColors.oro).font(.title2)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("\(value) estrellas")
                        }
                    }
                    TextField("Cuenta tu experiencia", text: $message, axis: .vertical)
                        .lineLimit(3...8)
                    ModerationNotice(fields: [message])
                }
                Section {
                    Text("Cada foto se envía para revisión. Tu nota y ubicación se adjuntan a la primera foto.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Compartir experiencia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(sending) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enviar") { Task { await submit() } }
                        .disabled(!valid || loading || sending || ContributionModeration.textIssue(in: [message]) != nil)
                }
            }
            .onChange(of: selected) { _, _ in Task { await loadPhotos() } }
            .sheet(isPresented: $choosingLocation) {
                AdditionalLocationEditor { location = $0 }
            }
            .interactiveDismissDisabled(sending)
        }
    }
}
