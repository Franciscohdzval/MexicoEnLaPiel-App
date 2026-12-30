import Charts
import SwiftUI
import UIKit

private struct RankedPost: Identifiable {
    let post: FeedPost
    let likeCount: Int

    var id: String { post.id }
}

struct PopularView: View {
    let posts: [FeedPost]
    let likeCounts: [String: Int]

    @State private var selectedKind: ContributionKind?

    private var rankedPosts: [RankedPost] {
        posts
            .filter { selectedKind == nil || $0.kind == selectedKind }
            .map { RankedPost(post: $0, likeCount: likeCounts[$0.id, default: 0]) }
            .filter { $0.likeCount > 0 }
            .sorted {
                if $0.likeCount == $1.likeCount { return $0.post.title < $1.post.title }
                return $0.likeCount > $1.likeCount
            }
            .prefix(7)
            .map { $0 }
    }

    private var totalLikes: Int {
        posts
            .filter { selectedKind == nil || $0.kind == selectedKind }
            .reduce(0) { $0 + likeCounts[$1.id, default: 0] }
    }

    private var peakLikes: Int { max(rankedPosts.first?.likeCount ?? 0, 1) }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 25) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PULSO DE LA COMUNIDAD")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.7)
                            .foregroundStyle(AppColors.oro)
                        Text("Lo que más\nnos gusta.")
                            .font(.system(size: 35, weight: .semibold, design: .serif))
                            .tracking(-1)
                            .foregroundStyle(AppColors.tinta)
                        Text("Descubre las historias que están conquistando a la comunidad.")
                            .font(.subheadline)
                            .lineSpacing(3)
                            .foregroundStyle(AppColors.tinta.opacity(0.62))
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)

                    HStack(spacing: 12) {
                        statCard(title: "ME GUSTA", value: "\(totalLikes)", symbol: "heart.fill", tint: AppColors.chile)
                        statCard(title: "EN EL RANKING", value: "\(rankedPosts.count)", symbol: "chart.bar.fill", tint: AppColors.verde)
                    }
                    .padding(.horizontal, 18)

                    categoryFilters

                    if rankedPosts.isEmpty {
                        emptyState
                    } else {
                        chartCard
                        rankingList
                    }

                    Label("Conteo personal guardado en este dispositivo.", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(AppColors.tinta.opacity(0.52))
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Popular")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    private var categoryFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip("Todo", kind: nil)
                ForEach(ContributionKind.allCases) { kind in
                    categoryChip(kind.title, kind: kind)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ranking por likes")
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(AppColors.tinta)
                Spacer()
                Label("ME GUSTA", systemImage: "heart.fill")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(AppColors.chile)
            }

            if selectedKind == nil {
                HStack(spacing: 12) {
                    ForEach(ContributionKind.allCases) { kind in
                        HStack(spacing: 5) {
                            Circle().fill(kind.accentColor).frame(width: 7, height: 7)
                            Text(kind.title)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(AppColors.tinta.opacity(0.58))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.top, 1)
            }

            Chart(rankedPosts) { item in
                BarMark(
                    x: .value("Me gusta", item.likeCount),
                    y: .value("Publicación", item.post.title)
                )
                .foregroundStyle(item.post.kind.accentColor.gradient)
                .cornerRadius(6)
                .annotation(position: .trailing, alignment: .center) {
                    Text("\(item.likeCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppColors.tinta.opacity(0.7))
                }
            }
            .chartXScale(domain: 0...peakLikes)
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(position: .bottom, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(AppColors.linea.opacity(0.7))
                    AxisValueLabel().foregroundStyle(AppColors.tinta.opacity(0.55))
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisValueLabel().foregroundStyle(AppColors.tinta)
                }
            }
            .chartPlotStyle { plot in
                plot.padding(.leading, 5).padding(.trailing, 18)
            }
            .frame(height: CGFloat(max(rankedPosts.count, 1) * 48))
            .accessibilityLabel("Gráfico de publicaciones ordenadas por me gusta")
        }
        .padding(18)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.linea.opacity(0.52), lineWidth: 1))
        .shadow(color: AppColors.tinta.opacity(0.045), radius: 15, y: 7)
        .padding(.horizontal, 16)
    }

    private var rankingList: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                Text("Favoritos de la comunidad")
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .foregroundStyle(AppColors.tinta)
                Spacer()
                Image(systemName: "sparkles")
                    .foregroundStyle(AppColors.oro)
            }
            .padding(.horizontal, 20)

            LazyVStack(spacing: 12) {
                ForEach(Array(rankedPosts.enumerated()), id: \.element.id) { index, item in
                    rankingRow(item, position: index + 1)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "heart.text.square")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(AppColors.chile)
                .frame(width: 56, height: 56)
                .background(AppColors.chile.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("El ranking empieza contigo.")
                .font(.system(size: 21, weight: .semibold, design: .serif))
                .foregroundStyle(AppColors.tinta)
            Text("Cuando marques una historia con Me gusta, aparecerá aquí con su conteo.")
                .font(.subheadline)
                .lineSpacing(3)
                .foregroundStyle(AppColors.tinta.opacity(0.62))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.linea.opacity(0.55), lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private func statCard(title: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(AppColors.tinta)
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(AppColors.tinta.opacity(0.55))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppColors.linea.opacity(0.5), lineWidth: 1))
    }

    private func categoryChip(_ title: String, kind: ContributionKind?) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            withAnimation(.snappy(duration: 0.22)) { selectedKind = kind }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? .white : AppColors.tinta.opacity(0.7))
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .background(isSelected ? AppColors.verdeFondo : AppColors.superficie, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? .clear : AppColors.linea.opacity(0.65), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func rankingRow(_ item: RankedPost, position: Int) -> some View {
        HStack(spacing: 12) {
            Text(String(format: "%02d", position))
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(position == 1 ? AppColors.oro : AppColors.tinta.opacity(0.48))
                .frame(width: 25)

            thumbnail(for: item.post)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.post.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.tinta)
                    .lineLimit(1)
                Label(item.post.location.isEmpty ? item.post.kind.title : item.post.location, systemImage: item.post.kind.symbol)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppColors.tinta.opacity(0.56))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Label("\(item.likeCount)", systemImage: "heart.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppColors.chile)
        }
        .padding(12)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppColors.linea.opacity(0.42), lineWidth: 1))
    }

    @ViewBuilder
    private func thumbnail(for post: FeedPost) -> some View {
        if let photoData = post.photoData, let image = UIImage(data: photoData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        } else if let imageName = post.imageName {
            Image(imageName)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        } else {
            Image(systemName: post.kind.symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(post.kind.accentColor)
                .frame(width: 48, height: 48)
                .background(post.kind.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }
}
