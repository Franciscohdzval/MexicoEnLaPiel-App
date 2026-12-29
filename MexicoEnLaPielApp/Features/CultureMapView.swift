import MapKit
import SwiftUI

struct CultureMapView: View {
    let posts: [FeedPost]

    @State private var position: MapCameraPosition = .region(Self.mexicoRegion)
    @State private var selectedKind: ContributionKind?
    @State private var selectedPostID: String?

    private static let mexicoRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
        span: MKCoordinateSpan(latitudeDelta: 19, longitudeDelta: 19)
    )

    private var visiblePosts: [FeedPost] {
        posts.filter { post in
            post.coordinate != nil && (selectedKind == nil || post.kind == selectedKind)
        }
    }

    private var selectedPost: FeedPost? {
        visiblePosts.first { $0.id == selectedPostID }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        filterChip("Todo", kind: nil)
                        ForEach(ContributionKind.allCases) { kind in
                            filterChip(kind.title, kind: kind)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .background(AppColors.crema)

                Map(position: $position, selection: $selectedPostID) {
                    ForEach(visiblePosts) { post in
                        if let coordinate = post.coordinate {
                            Marker(post.title, coordinate: coordinate)
                                .tint(post.kind.accentColor)
                                .tag(post.id)
                        }
                    }
                }
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .overlay(alignment: .bottom) {
                    if let selectedPost {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(selectedPost.kind.title, systemImage: selectedPost.kind.symbol)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(selectedPost.kind.accentColor)
                            Text(selectedPost.title)
                                .font(.headline)
                                .foregroundStyle(AppColors.verde)
                            Text(selectedPost.location)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("Aportado por \(selectedPost.author)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .padding(14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: selectedPostID)
            }
            .navigationTitle("Mapa cultural")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func filterChip(_ title: String, kind: ContributionKind?) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            selectedKind = kind
            selectedPostID = nil
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? .white : AppColors.verde)
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .background(isSelected ? AppColors.verde : .white, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
