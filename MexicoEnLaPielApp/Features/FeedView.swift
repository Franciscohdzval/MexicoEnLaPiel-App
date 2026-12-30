import SwiftUI
import UIKit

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
    @State private var selectedAuthor: SharedCultureProfile?
    @FocusState private var destinationSearchFocused: Bool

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

    private var smartFilters: [String] {
        switch selectedKind {
        case .recipe: return ["Con chile", "Con carne", "Vegetariano", "Postre"]
        case .drink: return ["Con alcohol", "Sin alcohol", "Agua fresca", "Caliente"]
        case .place, .none: return []
        }
    }

    private var featuredPost: FeedPost? { visiblePosts.first }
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
        guard let featuredPost else { return [] }
        return visiblePosts.filter { $0.id != featuredPost.id }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    masthead

                    destinationSearch

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            filterChip("Platillos", kind: .recipe)
                            filterChip("Bebidas", kind: .drink)
                            filterChip("Lugares", kind: .place)
                        }
                        .padding(.horizontal, 20)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FeedOrder.allCases) { order in
                                orderChip(order)
                            }
                        }
                        .padding(.horizontal, 20)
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
                        if let featuredPost {
                            FeaturedStoryCard(
                                post: featuredPost,
                                likeCount: likeCounts[featuredPost.id, default: 0],
                                isLiked: likedPostIDs.contains(featuredPost.id),
                                onLike: { onToggleLike(featuredPost.id) },
                                isInJournal: memories.contains { $0.postID == featuredPost.id },
                                onRecord: { selectedExperiencePost = featuredPost },
                                onOpenMap: onOpenMap,
                                onOpenAuthor: { selectedAuthor = .author(of: featuredPost, in: posts) }
                            )
                                .padding(.horizontal, 18)
                        }

                        mapInvitation

                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .lastTextBaseline) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("DE NUESTRA GENTE")
                                        .font(.system(size: 10, weight: .bold)).tracking(1.7)
                                        .foregroundStyle(AppColors.oro)
                                    Text("Más historias")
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
                                        onOpenAuthor: { selectedAuthor = .author(of: post, in: posts) }
                                    )
                                }
                            }
                            .padding(.horizontal, 16)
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
                            onOpenAuthor: { selectedAuthor = .author(of: post, in: posts) }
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
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("LA CULTURA SIGUE CONTIGO").font(.system(size: 9, weight: .bold)).tracking(1.4).foregroundStyle(AppColors.oro)
                    Text("Lo que sabes\ntambién es México.")
                        .font(.system(size: 22, weight: .semibold, design: .serif)).tracking(-0.4).foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    Label("Comparte tu historia", systemImage: "arrow.right").font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.82)).padding(.top, 3)
                }
                Spacer(minLength: 0)
                Image(systemName: "sun.dust.fill").font(.system(size: 43, weight: .ultraLight)).foregroundStyle(AppColors.oro.opacity(0.88))
                    .frame(width: 64, height: 64).background(.white.opacity(0.07), in: Circle())
            }
            .padding(20)
            .background(LinearGradient(colors: [AppColors.verdeFondo, AppColors.verdeFondo.opacity(0.82)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func filterChip(_ title: String, kind: ContributionKind) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                selectedKind = isSelected ? nil : kind
                selectedSmartFilter = nil
            }
        } label: {
            HStack(spacing: 7) {
                CulturalCategoryIcon(kind: kind, size: 19)
                Text(title).font(.subheadline.weight(.semibold))
            }
                .foregroundStyle(isSelected ? .white : AppColors.tinta.opacity(0.78))
                .padding(.horizontal, 16).padding(.vertical, 10)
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

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            cover
            LinearGradient(colors: [.clear, .black.opacity(0.07), .black.opacity(0.69)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    CulturalCategoryIcon(kind: post.kind, size: 16)
                    Text("HISTORIA DESTACADA").font(.system(size: 9, weight: .bold)).tracking(1.3)
                }
                .foregroundStyle(.white.opacity(0.9))
                Text(post.title).font(.system(size: 31, weight: .semibold, design: .serif)).tracking(-0.8)
                    .foregroundStyle(.white).lineLimit(2)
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
                Text(post.details).font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.69)).lineSpacing(3).lineLimit(3)
                HStack(spacing: 17) {
                    Button(action: onLike) {
                        Label("\(likeCount)", systemImage: isLiked ? "heart.fill" : "heart")
                            .foregroundStyle(isLiked ? AppColors.chile : AppColors.tinta.opacity(0.68))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isLiked ? "Quitar me gusta. \(likeCount) me gusta" : "Me gusta. \(likeCount) me gusta")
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
                LinearGradient(colors: [Color(red: 0.063, green: 0.067, blue: 0.078).opacity(0.48), .clear],
                               startPoint: .leading, endPoint: .trailing)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
    }
}
