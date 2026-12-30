import SwiftUI
import UIKit

private struct RankedPost: Identifiable {
    let post: FeedPost
    let likes: Int
    var id: String { post.id }
}

private enum PopularPalette {
    static func color(for kind: ContributionKind) -> Color {
        switch kind {
        case .recipe: return Color(red: 0.96, green: 0.48, blue: 0.37)
        case .place: return Color(red: 0.20, green: 0.78, blue: 0.56)
        case .drink: return Color(red: 0.91, green: 0.65, blue: 0.25)
        }
    }
}

struct PopularView: View {
    let posts: [FeedPost]
    let likeCounts: [String: Int]

    @State private var selectedKind: ContributionKind?
    @State private var selectedPost: RankedPost?

    private var likedPosts: [RankedPost] {
        posts.compactMap { post in
            let count = max(0, likeCounts[post.id, default: 0])
            return count > 0 ? RankedPost(post: post, likes: count) : nil
        }
        .sorted {
            if $0.likes != $1.likes { return $0.likes > $1.likes }
            if $0.post.title != $1.post.title { return $0.post.title < $1.post.title }
            return $0.id < $1.id
        }
    }

    private var filteredPosts: [RankedPost] {
        likedPosts.filter { selectedKind == nil || $0.post.kind == selectedKind }
    }

    private var totalLikes: Int { likedPosts.reduce(0) { $0 + $1.likes } }

    private func likes(for kind: ContributionKind) -> Int {
        likedPosts.filter { $0.post.kind == kind }.reduce(0) { $0 + $1.likes }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    heading
                    overview
                    filters

                    if filteredPosts.isEmpty {
                        emptyState
                    } else {
                        rankingChart
                        rankingList
                    }

                    if totalLikes > 0 {
                        distribution
                    }

                    Label("Los me gusta se guardan en este dispositivo.", systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(AppColors.tinta.opacity(0.58))
                        .padding(.bottom, 12)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Popular")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .sheet(item: $selectedPost) { item in
                postDetail(item)
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("TENDENCIAS", systemImage: "waveform.path")
                .font(.caption.weight(.bold))
                .tracking(1.6)
                .foregroundStyle(AppColors.verde)
            Text("Lo más gustado")
                .font(.system(.largeTitle, design: .default, weight: .bold))
                .tracking(-1.3)
                .foregroundStyle(AppColors.tinta)
                .fixedSize(horizontal: false, vertical: true)
            Text("Explora los favoritos y cómo se reparten los me gusta.")
                .font(.subheadline)
                .foregroundStyle(AppColors.tinta.opacity(0.72))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background {
            ZStack(alignment: .trailing) {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(
                        colors: [AppColors.superficieElevada, AppColors.superficie, AppColors.halo.opacity(0.38)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                MitlaPattern()
                    .frame(width: 170)
                    .mask(
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .accessibilityHidden(true)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(LinearGradient(colors: [AppColors.verde.opacity(0.32), AppColors.linea.opacity(0.5)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var overview: some View {
        HStack(spacing: 12) {
            metric("Me gusta", value: totalLikes, symbol: "heart.fill", color: PopularPalette.color(for: .recipe))
            metric("Publicaciones", value: likedPosts.count, symbol: "chart.bar.xaxis", color: AppColors.verde)
        }
    }

    private func metric(_ title: String, value: Int, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
            Text(value.formatted())
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .foregroundStyle(AppColors.tinta)
                .contentTransition(.numericText())
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppColors.tinta.opacity(0.65))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(AppColors.linea.opacity(0.55), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton("Todo", kind: nil)
                ForEach(ContributionKind.allCases) { kind in
                    filterButton(kind.title, kind: kind)
                }
            }
        }
        .contentMargins(.trailing, 4)
    }

    private func filterButton(_ title: String, kind: ContributionKind?) -> some View {
        let active = selectedKind == kind
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedKind = kind }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(active ? AppColors.crema : AppColors.tinta.opacity(0.75))
                .padding(.horizontal, 17)
                .padding(.vertical, 11)
                .background(active ? AppColors.tinta : AppColors.superficie, in: Capsule())
                .overlay(Capsule().stroke(active ? .clear : AppColors.linea.opacity(0.65), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var rankingChart: some View {
        let items = Array(filteredPosts.prefix(5))
        let maximum = max(items.first?.likes ?? 0, 1)
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ranking por me gusta")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                Text("Las cinco publicaciones con más votos.")
                    .font(.footnote)
                    .foregroundStyle(AppColors.tinta.opacity(0.58))
            }
            VStack(spacing: 16) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle()
                                .fill(PopularPalette.color(for: item.post.kind))
                                .frame(width: 8, height: 8)
                            Text(item.post.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.tinta)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Text(item.likes.formatted())
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(AppColors.tinta)
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(AppColors.linea.opacity(0.32))
                                HStack(spacing: 0) {
                                    ForEach(0..<4) { _ in
                                        Rectangle()
                                            .fill(AppColors.superficie.opacity(0.8))
                                            .frame(width: 1)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                    }
                                }
                                Capsule()
                                    .fill(LinearGradient(
                                        colors: [PopularPalette.color(for: item.post.kind).opacity(0.72), PopularPalette.color(for: item.post.kind)],
                                        startPoint: .leading, endPoint: .trailing
                                    ))
                                    .frame(width: geometry.size.width * CGFloat(item.likes) / CGFloat(maximum))
                            }
                            .clipShape(Capsule())
                        }
                        .frame(height: 12)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.post.title), \(item.likes) me gusta")
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(AppColors.linea.opacity(0.55), lineWidth: 1))
    }

    private var rankingList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Favoritos")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppColors.tinta)
            ForEach(Array(filteredPosts.prefix(7).enumerated()), id: \.element.id) { index, item in
                Button {
                    selectedPost = item
                } label: {
                    HStack(spacing: 12) {
                        Text(String(format: "%02d", index + 1))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(index == 0 ? AppColors.oro : AppColors.tinta.opacity(0.5))
                            .frame(width: 23)
                        PopularThumbnail(post: item.post)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.post.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.tinta)
                                .lineLimit(2)
                            Text(item.post.location.isEmpty ? item.post.kind.title : item.post.location)
                                .font(.caption)
                                .foregroundStyle(AppColors.tinta.opacity(0.6))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 2)
                        Label(item.likes.formatted(), systemImage: "heart.fill")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(PopularPalette.color(for: .recipe))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19))
                    .overlay(RoundedRectangle(cornerRadius: 19).stroke(AppColors.linea.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var distribution: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Distribución de me gusta")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                Text("Todas las categorías")
                    .font(.footnote)
                    .foregroundStyle(AppColors.tinta.opacity(0.65))
            }

            HStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(AppColors.linea.opacity(0.6), lineWidth: 15)
                    ForEach(ContributionKind.allCases) { kind in
                        let bounds = segmentBounds(for: kind)
                        if bounds.upperBound > bounds.lowerBound {
                            Circle()
                                .trim(from: bounds.lowerBound, to: bounds.upperBound)
                                .stroke(PopularPalette.color(for: kind), style: StrokeStyle(lineWidth: 15, lineCap: .butt))
                                .rotationEffect(.degrees(-90))
                        }
                    }
                    VStack(spacing: 2) {
                        Text(totalLikes.formatted())
                            .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                            .foregroundStyle(AppColors.tinta)
                        Text("Me gusta")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AppColors.tinta.opacity(0.65))
                    }
                }
                .frame(width: 104, height: 104)
                .padding(8)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 13) {
                    ForEach(ContributionKind.allCases) { kind in
                        let count = likes(for: kind)
                        let percent = Double(count) / Double(totalLikes)
                        HStack(spacing: 8) {
                            Circle()
                                .fill(PopularPalette.color(for: kind))
                                .frame(width: 9, height: 9)
                            Text(kind.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppColors.tinta)
                            Spacer(minLength: 4)
                            Text(percent.formatted(.percent.precision(.fractionLength(0))))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(AppColors.tinta.opacity(0.8))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(kind.title), \(count) me gusta, \(percent.formatted(.percent.precision(.fractionLength(0))))")
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(AppColors.linea.opacity(0.55), lineWidth: 1))
    }

    private func segmentBounds(for kind: ContributionKind) -> ClosedRange<Double> {
        guard totalLikes > 0 else { return 0...0 }
        let kinds = ContributionKind.allCases
        let preceding = kinds.prefix { $0 != kind }
        let start = Double(preceding.reduce(0) { $0 + likes(for: $1) }) / Double(totalLikes)
        let end = start + Double(likes(for: kind)) / Double(totalLikes)
        return min(start, 1)...min(end, 1)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "heart.text.square")
                .font(.title2)
                .foregroundStyle(AppColors.verde)
            Text("Todavía no hay favoritos")
                .font(.title3.weight(.bold))
                .foregroundStyle(AppColors.tinta)
            Text("Marca una publicación con Me gusta para verla en el ranking.")
                .font(.subheadline)
                .foregroundStyle(AppColors.tinta.opacity(0.65))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))
    }

    private func postDetail(_ item: RankedPost) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(item.post.title)
                        .font(.largeTitle.bold())
                    Label(item.post.location, systemImage: "mappin.and.ellipse")
                        .font(.subheadline)
                    Text(item.post.details)
                        .font(.body)
                    Label("\(item.likes) me gusta", systemImage: "heart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PopularPalette.color(for: .recipe))
                }
                .foregroundStyle(AppColors.tinta)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Publicación")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { selectedPost = nil }
                }
            }
        }
    }
}

private struct PopularThumbnail: View {
    let post: FeedPost

    var body: some View {
        Group {
            if let data = post.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let name = post.imageName {
                Image(name).resizable().scaledToFill()
            } else {
                Image(systemName: post.kind.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(PopularPalette.color(for: post.kind))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PopularPalette.color(for: post.kind).opacity(0.13))
            }
        }
        .frame(width: 50, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}


// Geometric fretwork inspired by the stone mosaics of Mitla, Oaxaca.
private struct MitlaPattern: View {
    var body: some View {
        Canvas { context, size in
            let unit: CGFloat = 7
            let step = unit * 2
            let color = AppColors.oro.opacity(0.42)
            for row in 0..<Int(size.height / step + 2) {
                for column in 0..<Int(size.width / (step * 2) + 2) {
                    let x = CGFloat(column) * step * 2 + (row.isMultiple(of: 2) ? 0 : step)
                    let y = CGFloat(row) * step
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: y + unit))
                    path.addLines([
                        CGPoint(x: x + unit, y: y + unit),
                        CGPoint(x: x + unit, y: y),
                        CGPoint(x: x + step * 2, y: y),
                        CGPoint(x: x + step * 2, y: y + step),
                        CGPoint(x: x + unit, y: y + step),
                        CGPoint(x: x + unit, y: y + unit * 2.5),
                        CGPoint(x: x + step * 1.5, y: y + unit * 2.5),
                        CGPoint(x: x + step * 1.5, y: y + unit * 1.5)
                    ])
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                }
            }
        }
    }
}
