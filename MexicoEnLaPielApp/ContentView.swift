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
            .tag(MainTab.feed)

            CultureMapView(posts: posts)
                .tag(MainTab.map)

            CommunityView(
                contributions: contributions,
                onAdd: { showingContributionForm = true }
            )
            .tag(MainTab.community)
        }
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 8) {
                tabButton(.feed, title: "Inicio", symbol: "square.grid.2x2")
                tabButton(.map, title: "Explorar", symbol: "map")

                Button { showingContributionForm = true } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 38)
                            .background(AppColors.verde, in: RoundedRectangle(cornerRadius: 15))
                        Text("Aportar")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppColors.verde)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Agregar una publicación")

                tabButton(.community, title: "Comunidad", symbol: "person.2")
            }
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 5)
            .background {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(alignment: .top) {
                        Rectangle().fill(AppColors.linea.opacity(0.7)).frame(height: 0.5)
                    }
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .tint(AppColors.verde)
        .sheet(isPresented: $showingContributionForm) {
            ContributionForm { contribution in
                modelContext.insert(contribution)
            }
        }
    }

    private func tabButton(_ tab: MainTab, title: String, symbol: String) -> some View {
        let isSelected = selectedTab == tab
        return Button { selectedTab = tab } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? AppColors.verde : AppColors.tinta.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 47)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
