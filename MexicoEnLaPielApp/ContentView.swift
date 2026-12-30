import SwiftUI
import SwiftData

private enum MainTab: Hashable {
    case feed
    case map
    case community
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CommunityContribution.createdAt, order: .reverse)
    private var contributions: [CommunityContribution]

    @State private var selectedTab: MainTab = .feed
    @State private var showingContributionForm = false
    @State private var likedPostIDs: Set<String> = []
    @State private var savedPostIDs: Set<String> = []

    private var posts: [FeedPost] {
        CulturalEntry.examples.map { FeedPost(entry: $0) } +
        contributions.map { FeedPost(contribution: $0) }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            FeedView(
                posts: posts,
                likedPostIDs: $likedPostIDs,
                savedPostIDs: $savedPostIDs,
                onAdd: { showingContributionForm = true },
                onOpenMap: { selectedTab = .map }
            )
            .tabItem { Label("Inicio", systemImage: "rectangle.stack.fill") }
            .tag(MainTab.feed)

            CultureMapView(posts: posts)
                .tabItem { Label("Mapa", systemImage: "map.fill") }
                .tag(MainTab.map)

            CommunityView(
                contributions: contributions,
                onAdd: { showingContributionForm = true }
            )
            .tabItem { Label("Comunidad", systemImage: "person.3.fill") }
            .tag(MainTab.community)
        }
        .tint(AppColors.chile)
        .toolbarBackground(AppColors.crema, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .sheet(isPresented: $showingContributionForm) {
            ContributionForm { contribution in
                modelContext.insert(contribution)
            }
        }
    }
}
