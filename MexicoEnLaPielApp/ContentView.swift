import SwiftUI
import SwiftData
import CoreLocation

private enum MainTab: Hashable {
    case feed
    case map
    case popular
    case contribute
    case profile
}

private struct EngagementSnapshot: Codable {
    var likedPostIDs: Set<String> = []
    var likeCounts: [String: Int] = [:]
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isLocallyLocked = LocalPasswordStore.isConfigured || UserDefaults.standard.bool(forKey: "session.signedOut")
    @AppStorage("session.signedOut") private var signedOut = false
    @StateObject private var community = RemoteCommunity.shared
    @State private var showingCommunityAccount = false
    @State private var continueAfterCommunityLogin = false
    @State private var communityError: String?
    @StateObject private var nearbyAlerts = NearbyNotificationService.shared
    @State private var notificationPost: FeedPost?
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CommunityContribution.createdAt, order: .reverse)
    private var contributions: [CommunityContribution]

    @State private var selectedTab: MainTab = .feed
    @State private var showingContributionForm = false
    @State private var suggestedPostID: String?
    @State private var suggestedPost: FeedPost?
    @State private var showingProfile = false
    @State private var openedSharedProfile: SharedCultureProfile?
    @State private var profileImportFailed = false
    @AppStorage("shared.culture.profiles.v1") private var sharedProfilesData = Data()
    @State private var continueToContributionAfterProfile = false
    @State private var savedPostIDs: Set<String> = []
    @AppStorage("saved.postIDs.v1") private var savedPostsData = Data()
    @AppStorage("engagement.snapshot.v1") private var engagementData = Data()
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()
    @AppStorage("userProfile.name") private var profileName = ""
    @AppStorage("userProfile.id") private var profileID = ""
    @AppStorage("userProfile.handle") private var profileHandle = ""
    @AppStorage("userProfile.bio") private var profileBio = ""
    @AppStorage("appearance.mode") private var appearanceMode = ""
    @AppStorage("appearance.darkMode") private var legacyDarkAppearance = true

    private var appearance: AppAppearance {
        AppAppearance.resolve(appearanceMode, legacyDark: legacyDarkAppearance)
    }

    private var posts: [FeedPost] {
        let base = CulturalEntry.examples.map { FeedPost(entry: $0) } +
        community.posts + contributions.filter { !profileID.isEmpty && $0.ownerID == profileID }.map { FeedPost(contribution: $0) }
        return base.map { post in
            var updated = post
            updated.communityRating = community.ratingSummaries[post.id]
            guard post.kind != .place else { return updated }
            for shared in community.sharedLocations where shared.post_id == post.id {
                let place = shared.location
                let duplicate = updated.mapLocations.contains {
                    CLLocation(latitude: $0.latitude, longitude: $0.longitude)
                        .distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude)) < 100
                }
                if !duplicate { updated.mapLocations.append(place) }
            }
            return updated
        }
    }

    private var publicPosts: [FeedPost] {
        posts.filter { $0.publicationStatus == "published" }
    }

    private var ownPendingPosts: [FeedPost] {
        guard let userID = community.user?.id else { return [] }
        return community.posts.filter { $0.ownerID == userID && $0.publicationStatus == "pending" }
    }

    private var engagement: EngagementSnapshot {
        var snapshot = (try? JSONDecoder().decode(EngagementSnapshot.self, from: engagementData)) ?? EngagementSnapshot()
        snapshot.likeCounts = snapshot.likeCounts.filter { $0.key.hasPrefix("local-") }
        for (id, count) in community.counts { snapshot.likeCounts[id] = count }
        snapshot.likedPostIDs = Set(snapshot.likedPostIDs.filter { $0.hasPrefix("local-") }).union(community.liked)
        return snapshot
    }

    private var journalEntries: [CulturalMemory] { CulturalJournalStore.entries(from: journalData) }

    var body: some View {
        Group {
            switch community.sessionState {
            case .checking:
                ProgressView("Comprobando tu sesión…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { PremiumPageBackground() }
            case .signedOut:
                NavigationStack {
                    RemoteAccountView(onAuthenticated: {})
                }
            case .unavailable:
                VStack(spacing: 16) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle)
                    Text("No pudimos verificar tu sesión").font(.title2.weight(.semibold))
                    Text("Conéctate a internet para acceder a la comunidad.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Reintentar") { Task { await community.start() } }
                        .buttonStyle(.borderedProminent)
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { PremiumPageBackground() }
            case .signedIn:
                if isLocallyLocked {
                    LocalUnlockView {
                        signedOut = false
                        isLocallyLocked = false
                        openNotificationPost()
                    }
                } else {
                    unlockedContent
                }
            }
        }
        .task { await community.start() }
        .onChange(of: savedPostsData) { _, _ in community.schedulePrivateState() }
        .onChange(of: journalData) { _, _ in community.schedulePrivateState() }
        .onChange(of: community.user?.id) { old, new in
            if old != nil && new == nil { nearbyAlerts.stop() }
        }
        .onOpenURL { url in
            do {
                let profile = try SharedCultureProfile.read(from: url)
                sharedProfilesData = SharedCultureProfile.saving(profile, in: sharedProfilesData)
                openedSharedProfile = profile
            } catch {
                profileImportFailed = true
            }
        }
        .task(id: community.sessionState.rawValue + posts.flatMap { [$0.id] + $0.mapLocations.map(\.id) }.joined(separator: "|")) {
            if community.sessionState == .signedIn { nearbyAlerts.configure(posts: posts) }
            else { nearbyAlerts.stop() }
        }
        .onChange(of: nearbyAlerts.openPostID) { _, _ in
            if !isLocallyLocked { openNotificationPost() }
        }
        .sheet(item: $notificationPost) { post in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(post.title).font(.largeTitle.weight(.semibold))
                        Label(post.location, systemImage: "mappin.and.ellipse").foregroundStyle(AppColors.verde)
                        CulturalStorySections(kind: post.kind, history: post.details, preparation: post.preparation)
                        Button("Explorar en el mapa") {
                            notificationPost = nil
                            selectedTab = .map
                        }.buttonStyle(.borderedProminent)
                    }
                    .padding(20)
                }
                .navigationTitle("Sugerencia cercana")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { notificationPost = nil } } }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await nearbyAlerts.refreshPermissions()
                    await community.start()
                }
            }
            if phase == .background && LocalPasswordStore.isConfigured {
                isLocallyLocked = true
            }
        }
        .tint(AppColors.rosaMexicano)
        .preferredColorScheme(appearance.colorScheme)
    }

    private func signOut() {
        if community.user != nil {
            Task {
                do { try await community.signOut(); nearbyAlerts.stop(); selectedTab = .feed }
                catch { communityError = error.localizedDescription }
            }
            return
        }
        guard LocalPasswordStore.isConfigured else { return }
        nearbyAlerts.stop()
        signedOut = true
        isLocallyLocked = true
        selectedTab = .feed
    }

    private func openNotificationPost() {
        guard let id = nearbyAlerts.openPostID else { return }
        nearbyAlerts.openPostID = nil
        notificationPost = posts.first { $0.id == id }
    }

    private var unlockedContent: some View {
        navigation
        .tint(AppColors.rosaMexicano)
        .preferredColorScheme(appearance.colorScheme)
        .onAppear {
            if let storedIDs = try? JSONDecoder().decode(Set<String>.self, from: savedPostsData) {
                savedPostIDs = storedIDs
            }
        }
        .onChange(of: savedPostIDs) { _, updatedIDs in
            savedPostsData = (try? JSONEncoder().encode(updatedIDs)) ?? Data()
        }
        .sheet(item: $openedSharedProfile) { profile in
            NavigationStack {
                PublicCultureProfileView(profile: profile)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cerrar") { openedSharedProfile = nil }
                        }
                    }
            }
        }
        .alert("No se pudo abrir el perfil", isPresented: $profileImportFailed) {
            Button("Aceptar", role: .cancel) { }
        } message: {
            Text("Comprueba que el archivo sea un perfil válido de México en la Piel.")
        }
        .sheet(isPresented: $showingContributionForm, onDismiss: openSuggestedPost) {
            ContributionForm(defaultAuthorName: profileName, defaultOwnerID: profileID, onSave: { contribution in
                try await community.publish(contribution)
                selectedTab = .feed
            }, onOpenExisting: { id in
                suggestedPostID = id
            })
        }
        .sheet(item: $suggestedPost) { post in
            FeedDiscoveryDetail(post: post, likes: engagement.likeCounts[post.id, default: 0],
                                isLiked: engagement.likedPostIDs.contains(post.id),
                                existing: journalEntries.first { $0.postID == post.id },
                                onLike: { toggleLike(post.id) }, onRecordExperience: saveMemory)
        }
        .sheet(isPresented: $showingCommunityAccount, onDismiss: {
            if continueAfterCommunityLogin && community.user != nil {
                continueAfterCommunityLogin = false
                showingContributionForm = true
            } else { continueAfterCommunityLogin = false }
        }) {
            NavigationStack {
                RemoteAccountView(onAuthenticated: { showingCommunityAccount = false })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { showingCommunityAccount = false } } }
            }
        }
        .alert("Comunidad", isPresented: Binding(get: { communityError != nil }, set: { if !$0 { communityError = nil } })) {
            Button("Aceptar", role: .cancel) { communityError = nil }
        } message: { Text(communityError ?? "") }
        .sheet(isPresented: $showingProfile, onDismiss: continueAfterProfileDismissal) {
            ProfileView(
                posts: posts,
                onSave: {
                    showingProfile = false
                    Task {
                        do { try await community.syncProfile() }
                        catch { community.restoreProfile(); communityError = error.localizedDescription }
                    }
                },
                onCancel: { showingProfile = false }
            )
        }
    }

    @ViewBuilder
    private var navigation: some View {
        if #available(iOS 26.0, *) {
            tabs
                .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            tabs
                .toolbar(.hidden, for: .tabBar)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack(spacing: 8) {
                        tabButton(.feed, title: "Inicio", symbol: "square.grid.2x2")
                        tabButton(.map, title: "Explorar", symbol: "map")

                        Button(action: requestContribution) {
                            VStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 46, height: 36)
                                    .background(LinearGradient(colors: [AppColors.bugambilia, AppColors.bugambilia.opacity(0.90)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .shadow(color: AppColors.verde.opacity(0.24), radius: 12, y: 5)
                                Text("Aportar")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AppColors.verde)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Agregar una publicación")

                        tabButton(.popular, title: "Popular", symbol: "chart.bar.xaxis")
                        tabButton(.profile, title: "Perfil", symbol: "person.crop.circle")
                    }
                    .padding(.horizontal, 13)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                            .fill(AppColors.superficie)
                            .overlay(alignment: .top) {
                                UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                                    .strokeBorder(
                                        LinearGradient(colors: [AppColors.oro.opacity(0.32), AppColors.linea.opacity(0.7)],
                                                       startPoint: .leading, endPoint: .trailing),
                                        lineWidth: 1
                                    )
                            }
                            .ignoresSafeArea(edges: .bottom)
                            .shadow(color: .black.opacity(0.10), radius: 12, y: -3)
                    }
                }
        }
    }

    private var tabs: some View {
        TabView(selection: Binding(
            get: { selectedTab },
            set: { tab in
                if tab == .contribute { requestContribution() }
                else { selectedTab = tab }
            }
        )) {
            FeedView(
                posts: publicPosts,
                pendingPosts: ownPendingPosts,
                likedPostIDs: engagement.likedPostIDs,
                likeCounts: engagement.likeCounts,
                onToggleLike: toggleLike,
                memories: journalEntries,
                onRecordExperience: saveMemory,
                savedPostIDs: $savedPostIDs,
                onAdd: requestContribution,
                onOpenProfile: { selectedTab = .profile },
                onOpenMap: { selectedTab = .map }
            )
            .tabItem { Label("Inicio", systemImage: "house") }
            .tag(MainTab.feed)

            CultureMapView(posts: publicPosts, memories: journalEntries, likeCounts: engagement.likeCounts, onRecordExperience: saveMemory, onAdd: requestContribution)
                .tabItem { Label("Explorar", systemImage: "map") }
                .tag(MainTab.map)

            Color.clear
                .tabItem { Label("Aportar", systemImage: "plus.circle.fill") }
                .tag(MainTab.contribute)

            PopularView(posts: publicPosts, likeCounts: engagement.likeCounts, onAdd: requestContribution)
                .tabItem { Label("Popular", systemImage: "chart.bar.xaxis") }
                .tag(MainTab.popular)

            ProfileTabView(posts: posts, savedPostIDs: savedPostIDs, onEditProfile: openProfile, onAdd: requestContribution, onSignOut: signOut, onRecordExperience: saveMemory)
                .tabItem { Label("Perfil", systemImage: "person.crop.circle") }
                .tag(MainTab.profile)
        }
    }

    private func openSuggestedPost() {
        guard let id = suggestedPostID else { return }
        suggestedPostID = nil
        if let post = posts.first(where: { $0.id == id }) {
            suggestedPost = post
        } else {
            Task {
                do { suggestedPost = try await community.existingPost(id) }
                catch { communityError = error.localizedDescription }
            }
        }
    }

    private func requestContribution() {
        guard community.user != nil else {
            continueAfterCommunityLogin = true
            showingCommunityAccount = true
            return
        }
        showingContributionForm = true
    }

    private func openProfile() {
        continueToContributionAfterProfile = false
        showingProfile = true
    }

    private func toggleLike(_ postID: String) {
        if postID.hasPrefix("local-") {
            var snapshot = engagement
            if snapshot.likedPostIDs.remove(postID) != nil {
                snapshot.likeCounts[postID] = max(0, (snapshot.likeCounts[postID] ?? 0) - 1)
            } else {
                snapshot.likedPostIDs.insert(postID)
                snapshot.likeCounts[postID, default: 0] += 1
            }
            engagementData = (try? JSONEncoder().encode(snapshot)) ?? Data()
            return
        }
        guard community.user != nil else { showingCommunityAccount = true; return }
        Task { do { try await community.setLike(postID) } catch { communityError = error.localizedDescription } }
    }

    private func saveMemory(_ memory: CulturalMemory) {
        journalData = CulturalJournalStore.encoded(CulturalJournalStore.upserting(memory, into: journalEntries))
    }

    private func continueAfterProfileDismissal() {
        guard continueToContributionAfterProfile, !profileName.isEmpty else { return }
        continueToContributionAfterProfile = false
        showingContributionForm = true
    }

    private func tabButton(_ tab: MainTab, title: String, symbol: String) -> some View {
        let isSelected = selectedTab == tab
        return Button { selectedTab = tab } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                    .frame(width: 40, height: 27)
                    .background(isSelected ? AppColors.verde.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? AppColors.verde : AppColors.tinta.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
