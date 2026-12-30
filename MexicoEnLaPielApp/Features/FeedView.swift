import SwiftUI
import UIKit

struct FeedView: View {
    let posts: [FeedPost]
    @Binding var likedPostIDs: Set<String>
    @Binding var savedPostIDs: Set<String>
    let onAdd: () -> Void
    let onOpenMap: () -> Void

    @State private var selectedKind: ContributionKind?

    private var visiblePosts: [FeedPost] {
        guard let selectedKind else { return posts }
        return posts.filter { $0.kind == selectedKind }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("MÉXICO EN LA PIEL")
                            .font(.caption.weight(.bold))
                            .tracking(2.4)
                            .foregroundStyle(AppColors.chile)

                        Text("México se vive,\nse comparte y se lleva en la piel.")
                            .font(.system(size: 32, weight: .semibold))
                            .tracking(-0.9)
                            .foregroundStyle(AppColors.verde)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Historias, sabores y lugares contados por su gente.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            filterChip("Todo", kind: nil)
                            ForEach(ContributionKind.allCases) { kind in
                                filterChip(kind.title, kind: kind)
                            }
                        }
                        .padding(.horizontal, 18)
                    }

                    Button(action: onOpenMap) {
                        HStack(spacing: 12) {
                            Image(systemName: "map.fill")
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Explora México en el mapa")
                                    .font(.headline)
                                Text("Encuentra publicaciones por lugar y región")
                                    .font(.caption)
                                    .opacity(0.85)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.bold())
                        }
                        .foregroundStyle(.white)
                        .padding(16)
                        .background(AppColors.verde, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)

                    LazyVStack(spacing: 18) {
                        ForEach(visiblePosts) { post in
                            FeedPostCard(
                                post: post,
                                isLiked: likedPostIDs.contains(post.id),
                                isSaved: savedPostIDs.contains(post.id),
                                onLike: { toggle(post.id, in: &likedPostIDs) },
                                onSave: { toggle(post.id, in: &savedPostIDs) }
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 24)
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background {
                LinearGradient(
                    colors: [AppColors.crema, Color.white],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Inicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onAdd) {
                        Label("Aportar", systemImage: "plus.circle.fill")
                    }
                    .tint(AppColors.chile)
                }
            }
        }
    }

    private func filterChip(_ title: String, kind: ContributionKind?) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            selectedKind = kind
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

    private func toggle(_ id: String, in values: inout Set<String>) {
        if values.contains(id) {
            values.remove(id)
        } else {
            values.insert(id)
        }
    }
}

private struct FeedPostCard: View {
    let post: FeedPost
    let isLiked: Bool
    let isSaved: Bool
    let onLike: () -> Void
    let onSave: () -> Void

    private var coverColors: [Color] {
        switch post.kind {
        case .recipe: return [AppColors.chile, Color(red: 0.84, green: 0.46, blue: 0.25)]
        case .place: return [AppColors.verde, Color(red: 0.46, green: 0.62, blue: 0.44)]
        case .drink: return [Color(red: 0.64, green: 0.38, blue: 0.15), Color(red: 0.89, green: 0.67, blue: 0.34)]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(String(post.author.prefix(1)).uppercased())
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(post.kind.accentColor, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(post.author)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.verde)
                    Label(post.location.isEmpty ? post.kind.title : post.location, systemImage: "mappin.and.ellipse")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(post.kind.singularTitle.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(post.kind.accentColor)
            }
            .padding(14)

            ZStack(alignment: .bottomLeading) {
                if let photoData = post.photoData, let image = UIImage(data: photoData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .clipped()
                } else if let imageName = post.imageName {
                    Image(imageName)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .clipped()
                } else {
                    LinearGradient(colors: coverColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle()
                        .fill(.white.opacity(0.12))
                        .frame(width: 180, height: 180)
                        .offset(x: 210, y: -70)
                    Image(systemName: post.kind.symbol)
                        .font(.system(size: 64, weight: .light))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.40)], startPoint: .center, endPoint: .bottom)
                Text(post.title)
                    .font(.system(size: 23, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    .padding(16)
            }
            .frame(height: 190)
            .clipped()

            VStack(alignment: .leading, spacing: 12) {
                Text(post.title)
                    .font(.title3.bold())
                    .foregroundStyle(AppColors.verde)

                Text(post.details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)

                HStack(spacing: 18) {
                    Button(action: onLike) {
                        Label(isLiked ? "Te gusta" : "Me gusta", systemImage: isLiked ? "heart.fill" : "heart")
                            .foregroundStyle(isLiked ? AppColors.chile : AppColors.verde)
                    }
                    .buttonStyle(.plain)

                    Button(action: onSave) {
                        Label(isSaved ? "Guardado" : "Guardar", systemImage: isSaved ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(isSaved ? AppColors.chile : AppColors.verde)
                    }
                    .buttonStyle(.plain)

                    Spacer()
                    if post.coordinate != nil {
                        Label("Mapa", systemImage: "location.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppColors.verde)
                    }
                }
                .font(.caption.weight(.semibold))
            }
            .padding(14)
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 22))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: AppColors.tinta.opacity(0.055), radius: 18, y: 7)
    }
}
