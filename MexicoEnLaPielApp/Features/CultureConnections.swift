import SwiftUI
import UIKit
import CoreTransferable
import UniformTypeIdentifiers

// Fixed milestones keep levels stable as the catalog grows.
struct CulturalLevel: Identifiable {
    let id: Int
    let name: String
    let symbol: String
    let color: Color
    var threshold: Int { Self.milestones[id - 1] }
    static let milestones = [0, 5, 12, 22, 35, 52, 74, 102, 137, 180]

    static let all: [CulturalLevel] = [
        .init(id: 1, name: "Agave", symbol: "leaf.fill", color: Color(red: 0.39, green: 0.69, blue: 0.63)),
        .init(id: 2, name: "Cacao", symbol: "leaf.circle.fill", color: Color(red: 0.68, green: 0.43, blue: 0.31)),
        .init(id: 3, name: "Comal", symbol: "flame.fill", color: Color(red: 0.90, green: 0.43, blue: 0.28)),
        .init(id: 4, name: "Talavera", symbol: "camera.macro", color: Color(red: 0.38, green: 0.55, blue: 0.88)),
        .init(id: 5, name: "Monarca", symbol: "butterfly.fill", color: Color(red: 0.93, green: 0.57, blue: 0.23)),
        .init(id: 6, name: "Pirámide", symbol: "building.columns.fill", color: Color(red: 0.73, green: 0.62, blue: 0.43)),
        .init(id: 7, name: "Alebrije", symbol: "pawprint.fill", color: Color(red: 0.77, green: 0.40, blue: 0.67)),
        .init(id: 8, name: "Jaguar", symbol: "cat.fill", color: Color(red: 0.87, green: 0.61, blue: 0.27)),
        .init(id: 9, name: "Quetzal", symbol: "bird.fill", color: Color(red: 0.30, green: 0.73, blue: 0.57)),
        .init(id: 10, name: "Sol de México", symbol: "sun.max.fill", color: Color(red: 0.95, green: 0.72, blue: 0.34))
    ]

    static func current(points: Int) -> CulturalLevel {
        all.last(where: { max(0, points) >= $0.threshold }) ?? all[0]
    }
}

struct CulturalLevelBadge: View {
    let level: CulturalLevel
    var size: CGFloat = 66
    var locked = false

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [level.color.opacity(0.35), AppColors.superficie, level.color.opacity(0.12)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(level.color.opacity(0.72), lineWidth: 1)
            Circle().strokeBorder(level.color.opacity(0.3), lineWidth: 1).padding(size * 0.085)
            ForEach(0..<24, id: \.self) { tick in
                Capsule()
                    .fill(level.color.opacity(tick % 3 == 0 ? 0.8 : 0.35))
                    .frame(width: 1, height: size * (tick % 3 == 0 ? 0.065 : 0.035))
                    .offset(y: -size * 0.435)
                    .rotationEffect(.degrees(Double(tick) * 15))
            }
            CulturalEmblem(level: level)
                .frame(width: size * 0.59, height: size * 0.59)
        }
        .frame(width: size, height: size)
        .saturation(locked ? 0 : 1)
        .opacity(locked ? 0.48 : 1)
        .accessibilityLabel("Nivel \(level.id), \(level.name)")
    }
}

// Each distinct element counts once, even when it is tried in several places.
// Original contributions receive a bonus only after publication and confirmation.
struct CulturalAchievementProgress {
    let experienceIDs: Set<String>
    let originalIDs: Set<String>

    init(memories: [CulturalMemory], activity: CulturalLevelResponse?) {
        originalIDs = Set(activity?.original_ids ?? [])
        let personal = memories.filter { (1...5).contains($0.rating) }.map(\.postID)
        experienceIDs = Set(personal).union(activity?.experience_ids ?? []).union(originalIDs)
    }

    var experiences: Int { experienceIDs.count }
    var originals: Int { originalIDs.count }
    var bonus: Int { originals * 4 }
    var points: Int { experiences + bonus }
    var level: CulturalLevel { .current(points: points) }
    var next: CulturalLevel? { level.id < CulturalLevel.all.count ? CulturalLevel.all[level.id] : nil }
    var stageProgress: Double {
        guard let next else { return 1 }
        return min(1, max(0, Double(points - level.threshold) / Double(next.threshold - level.threshold)))
    }
}

struct CulturalLevelCard: View {
    let progress: CulturalAchievementProgress
    private var level: CulturalLevel { progress.level }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 15) {
                CulturalLevelBadge(level: level, size: 74)
                VStack(alignment: .leading, spacing: 5) {
                    Text("NIVEL CULTURAL · \(level.id) DE 10")
                        .font(.system(size: 10, weight: .bold)).tracking(1.1)
                        .foregroundStyle(level.color)
                    Text(level.name)
                        .font(.system(size: 25, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppColors.tinta)
                    Text("\(progress.points) puntos culturales")
                        .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.65))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold)).foregroundStyle(AppColors.tinta.opacity(0.4))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(level.color.opacity(0.15))
                    Capsule().fill(LinearGradient(colors: [level.color.opacity(0.65), level.color],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * progress.stageProgress)
                }
            }
            .frame(height: 7)
            HStack {
                Text(progress.next.map { "Siguiente · \($0.name)" } ?? "Nivel máximo")
                Spacer()
                if let next = progress.next {
                    Text("\(progress.points) / \(next.threshold) puntos")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(AppColors.tinta.opacity(0.65))
            HStack(alignment: .top, spacing: 12) {
                Label("\(progress.experiences) experiencias", systemImage: "star")
                Spacer(minLength: 0)
                Label("\(progress.originals) aportes originales", systemImage: "sparkles")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(AppColors.tinta.opacity(0.75))
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppColors.superficie)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(LinearGradient(colors: [level.color.opacity(0.12), .clear],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(level.color.opacity(0.25), lineWidth: 1))
    }
}

struct CulturalLevelsView: View {
    let progress: CulturalAchievementProgress
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Tu nivel cultural")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppColors.tinta)
                Text("Explora y comparte para avanzar. Cada elemento que registras o comentas cuenta una vez, aunque lo pruebes en varios lugares.")
                    .font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.7))
                VStack(alignment: .leading, spacing: 12) {
                    Label("Experiencia · +1 punto", systemImage: "star")
                    Text("Registra una nota personal o comparte una opinión o valoración pública aprobada.")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Label("Aporte original · +4 puntos extra", systemImage: "sparkles")
                    Text("Un elemento nuevo aprobado cuenta si confirmaste que lo probaste o visitaste. Incluye también el punto de experiencia. Las fotos y los comentarios de elementos existentes no suman otro aporte.")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Text("\(progress.experiences) experiencias + \(progress.bonus) puntos de aportes = \(progress.points) puntos")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(AppColors.tinta)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                ForEach(CulturalLevel.all) { level in
                    let unlocked = progress.points >= level.threshold
                    HStack(spacing: 15) {
                        CulturalLevelBadge(level: level, size: 52, locked: !unlocked)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(level.id) · \(level.name)")
                                .font(.headline).foregroundStyle(AppColors.tinta)
                            Text("\(level.threshold) puntos")
                                .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.6))
                        }
                        Spacer()
                        Image(systemName: unlocked ? "checkmark.seal.fill" : "lock")
                            .foregroundStyle(unlocked ? level.color : AppColors.tinta.opacity(0.35))
                    }
                    .padding(13)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                }
            }.padding(20)
        }
        .background { PremiumPageBackground() }
        .navigationTitle("Niveles culturales")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension UTType {
    static let mexicoCultureProfile = UTType(exportedAs: "com.franciscohdzval.mexicoenlapiel.profile", conformingTo: .json)
}

struct SharedCulturePost: Codable, Identifiable {
    let id: String
    let title: String
    let location: String
    let details: String
    let kind: String
    let photo: Data?

    init(_ post: FeedPost) {
        id = post.id
        title = post.title
        location = post.location
        details = post.details
        kind = post.kind.title
        let image = post.photoData.flatMap { UIImage(data: $0) } ?? post.imageName.flatMap { UIImage(named: $0) }
        if let image, image.size.width > 0, image.size.height > 0 {
            let ratio = min(1, 640 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            photo = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }.jpegData(compressionQuality: 0.75)
        } else {
            photo = nil
        }
    }
}

// A portable, explicitly shared snapshot. Private diary notes and saved posts are excluded.
struct SharedCultureProfile: Codable, Identifiable, Transferable {
    var version = 1
    let id: String
    let name: String
    let handle: String
    let bio: String
    let posts: [SharedCulturePost]
    let level: Int?
    let completion: Double?
    var exportedAt = Date()
    var avatar: Data? = nil
    var avatarPreset: String? = nil
    var city: String? = nil
    var website: String? = nil

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .mexicoCultureProfile) { profile in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Perfil-\(UUID().uuidString)")
                .appendingPathExtension("mexicocultureprofile")
            try JSONEncoder().encode(profile).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }

    static func author(of post: FeedPost, in posts: [FeedPost]) -> SharedCultureProfile {
        let authorID = post.ownerID ?? "author:\(post.author.lowercased())"
        let authored = posts.filter {
            if let owner = post.ownerID { return $0.ownerID == owner }
            return $0.ownerID == nil && $0.author.localizedCaseInsensitiveCompare(post.author) == .orderedSame
        }
        return .init(id: authorID, name: post.author, handle: "", bio: "",
                     posts: authored.map(SharedCulturePost.init), level: nil, completion: nil)
    }

    static func stored(from data: Data) -> [SharedCultureProfile] {
        (try? JSONDecoder().decode([SharedCultureProfile].self, from: data)) ?? []
    }

    static func read(from url: URL) throws -> SharedCultureProfile {
        guard url.isFileURL, url.pathExtension.lowercased() == "mexicocultureprofile" else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = attributes[.size] as? NSNumber, size.intValue <= 40_000_000 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let profile = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard profile.version == 1, !profile.id.isEmpty, !profile.name.isEmpty,
              profile.posts.count <= 1000 else { throw CocoaError(.fileReadCorruptFile) }
        return profile
    }

    static func saving(_ profile: SharedCultureProfile, in data: Data) -> Data {
        var profiles = stored(from: data).filter { $0.id != profile.id }
        profiles.insert(profile, at: 0)
        return (try? JSONEncoder().encode(profiles)) ?? data
    }
}

struct ProfileShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let profile: SharedCultureProfile

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                CulturalLevelBadge(level: CulturalLevel.all[min(9, max(0, (profile.level ?? 1) - 1))], size: 78)
                ProfileAvatar(name: profile.name, data: profile.avatar, preset: profile.avatarPreset ?? "photo", size: 74)
                Text(profile.name).font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("Comparte tu perfil con tus amigos. Podrán abrir tus publicaciones y tu nivel en México en la Piel.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Label("Tus experiencias privadas y sus notas no se incluyen.", systemImage: "lock.shield")
                    .font(.footnote).foregroundStyle(.secondary)
                ShareLink(item: profile, preview: SharePreview("Perfil de \(profile.name)", image: Image("BrandEmblem"))) {
                    Label("Compartir perfil", systemImage: "square.and.arrow.up")
                        .font(.headline).frame(maxWidth: .infinity).padding(15)
                        .background(AppColors.verde, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .foregroundStyle(AppColors.crema)
                }
                Text("El perfil compartido es una copia. Vuelve a enviarlo para compartir cambios posteriores.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { PremiumPageBackground() }
            .navigationTitle("Compartir perfil").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct PublicCultureProfileView: View {
    let profile: SharedCultureProfile
    @State private var selectedPost: SharedCulturePost?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ProfileBannerArtwork()
                    .frame(height: 100).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                Text(profile.name).font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppColors.tinta)
                if !profile.handle.isEmpty {
                    Text("@\(profile.handle)").font(.subheadline).foregroundStyle(AppColors.verde)
                }
                if !profile.bio.isEmpty {
                    Text(profile.bio).font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.7))
                }
                if let city = profile.city, !city.isEmpty {
                    Label(city, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(.secondary)
                }
                if let website = profile.website, let url = URL(string: website), url.scheme?.lowercased() == "https", url.host != nil {
                    Link(destination: url) { Label(url.host ?? website, systemImage: "link").font(.subheadline) }
                }
                FollowProfileButton(profile: profile)
                if let level = profile.level, (1...10).contains(level), let fraction = profile.completion {
                    let badge = CulturalLevel.all[level - 1]
                    HStack(spacing: 12) {
                        CulturalLevelBadge(level: badge, size: 54)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Nivel \(level) · \(badge.name)").font(.headline).foregroundStyle(AppColors.tinta)
                            Text("\(Int((min(1, max(0, fraction)) * 100).rounded()))% del catálogo")
                                .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.6))
                        }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                Text("Publicaciones · \(profile.posts.count)")
                    .font(.headline).foregroundStyle(AppColors.tinta)
                if profile.posts.isEmpty {
                    Text("Todavía no hay publicaciones en este perfil.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: columns, spacing: 5) {
                        ForEach(profile.posts) { post in
                            Button { selectedPost = post } label: {
                                SharedPostImage(post: post)
                                    .frame(height: 115).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(post.title)
                        }
                    }
                }
            }.padding(18)
        }
        .background { PremiumPageBackground() }
        .navigationTitle("Perfil cultural").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedPost) { post in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        SharedPostImage(post: post).frame(height: 260).clipped()
                        Text(post.kind.uppercased()).font(.caption.weight(.bold)).foregroundStyle(AppColors.verde)
                        Text(post.title).font(.largeTitle.weight(.semibold))
                        Label(post.location, systemImage: "mappin.and.ellipse").font(.subheadline)
                        Text(post.details).font(.body)
                    }.padding(18)
                }.navigationTitle("Publicación").navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

struct SharedPostImage: View {
    let post: SharedCulturePost
    var body: some View {
        GeometryReader { geo in
            Group {
                if let data = post.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(AppColors.verde.opacity(0.18))
                        .overlay(Image(systemName: "photo").foregroundStyle(AppColors.verde))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height).clipped()
        }
    }
}

struct SharedProfilesDirectory: View {
    @AppStorage("shared.culture.profiles.v1") private var data = Data()
    @AppStorage("friends.following.v1") private var followingData = Data()
    private var profiles: [SharedCultureProfile] { SharedCultureProfile.stored(from: data) }
    private var following: Set<String> { FriendConnections.ids(from: followingData) }

    var body: some View {
        List {
            if profiles.isEmpty {
                Text("Abre un perfil recibido de un amigo para guardarlo aquí.")
                    .foregroundStyle(.secondary)
            }
            if !profiles.filter({ following.contains($0.id) }).isEmpty {
                Section("Siguiendo") {
                    ForEach(profiles.filter { following.contains($0.id) }) { profile in row(profile) }
                }
            }
            if !profiles.filter({ !following.contains($0.id) }).isEmpty {
                Section("Perfiles recibidos") {
                    ForEach(profiles.filter { !following.contains($0.id) }) { profile in row(profile) }
                }
            }
        }
        .navigationTitle("Amigos")
    }

    private func row(_ profile: SharedCultureProfile) -> some View {
        NavigationLink {
            PublicCultureProfileView(profile: profile)
        } label: {
            HStack(spacing: 12) {
                ProfileAvatar(name: profile.name, data: profile.avatar, preset: profile.avatarPreset ?? "photo", size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name).font(.headline)
                    Text("\(profile.posts.count) publicaciones").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ExperienceShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: CulturalMemory
    let post: FeedPost?
    @State private var cardImage: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let cardImage {
                        Image(uiImage: cardImage).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        ShareLink(item: Image(uiImage: cardImage), preview: SharePreview(entry.title, image: Image(uiImage: cardImage))) {
                            Label("Compartir tarjeta", systemImage: "square.and.arrow.up").font(.headline)
                        }
                    }
                    ShareLink(item: entry.shareText) {
                        Label("Compartir como texto", systemImage: "text.bubble")
                            .font(.subheadline.weight(.semibold))
                    }
                }.padding(20)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Compartir experiencia").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .onAppear {
                guard cardImage == nil else { return }
                let renderer = ImageRenderer(content: ExperienceCard(entry: entry, post: post))
                renderer.scale = 2
                cardImage = renderer.uiImage
            }
        }
    }
}

private struct ExperienceCard: View {
    let entry: CulturalMemory
    let post: FeedPost?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image("BrandEmblem").resizable().scaledToFill().frame(width: 30, height: 30).clipShape(Circle())
                Text("MÉXICO EN LA PIEL").font(.system(size: 10, weight: .bold)).tracking(1.5)
            }
            if let post {
                Group {
                    if let data = post.photoData, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else if let name = post.imageName {
                        Image(name).resizable().scaledToFill()
                    } else {
                        Rectangle().fill(entry.kind.accentColor.opacity(0.2))
                    }
                }
                .frame(width: 316, height: 158).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            Text(entry.title).font(.system(size: 25, weight: .semibold, design: .rounded)).lineLimit(2)
            Text(entry.location).font(.subheadline).foregroundStyle(.white.opacity(0.72))
            Text(String(repeating: "★", count: max(1, min(5, entry.rating))))
                .font(.system(size: 20)).foregroundStyle(Color(red: 0.95, green: 0.72, blue: 0.39))
            if !entry.note.isEmpty { Text(entry.note).font(.subheadline).lineLimit(3) }
            Text("MIS EXPERIENCIAS").font(.system(size: 9, weight: .bold)).tracking(1.4)
                .foregroundStyle(.white.opacity(0.6))
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(width: 352, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.08, blue: 0.11),
                                            Color(red: 0.33, green: 0.13, blue: 0.21)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

// Original vector emblems for the ten cultural levels.
private struct CulturalEmblem: View {
    let level: CulturalLevel

    var body: some View {
        Canvas { context, size in
            var drawing = context
            drawing.scaleBy(x: size.width / 100, y: size.height / 100)
            let ink = level.color
            func polygon(_ points: [CGPoint], opacity: Double = 1) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
                drawing.fill(path, with: .color(ink.opacity(opacity)))
            }
            func line(_ points: [CGPoint], width: CGFloat = 3, opacity: Double = 1) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                drawing.stroke(path, with: .color(ink.opacity(opacity)),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ opacity: Double = 1) {
                drawing.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)),
                             with: .color(ink.opacity(opacity)))
            }
            func ring(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ width: CGFloat = 3) {
                drawing.stroke(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)),
                               with: .color(ink), lineWidth: width)
            }
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            switch level.id {
            case 1: // Agave
                for (x, y) in [(12.0, 40.0), (25, 22), (40, 10), (60, 10), (75, 22), (88, 40)] {
                    polygon([p(50, 88), p((x + 50) / 2 - 7, (y + 88) / 2), p(x, y),
                             p((x + 50) / 2 + 7, (y + 88) / 2)], opacity: 0.9)
                }
                line([p(23, 90), p(77, 90)], width: 4)
            case 2: // Cacao pod
                var pod = Path()
                pod.move(to: p(49, 12))
                pod.addQuadCurve(to: p(83, 49), control: p(84, 19))
                pod.addQuadCurve(to: p(49, 91), control: p(80, 78))
                pod.addQuadCurve(to: p(17, 49), control: p(17, 79))
                pod.addQuadCurve(to: p(49, 12), control: p(21, 21))
                drawing.stroke(pod, with: .color(ink), lineWidth: 5)
                for x in [32.0, 50.0, 68.0] {
                    var rib = Path()
                    rib.move(to: p(49, 17))
                    rib.addQuadCurve(to: p(49, 85), control: p(x, 49))
                    drawing.stroke(rib, with: .color(ink), lineWidth: 3)
                }
                line([p(49, 14), p(54, 6), p(65, 5)])
            case 3: // Comal and heat
                ring(12, 57, 76, 24, 5)
                line([p(17, 73), p(24, 84), p(76, 84), p(84, 73)], width: 4)
                for x in [32.0, 50.0, 68.0] {
                    var heat = Path()
                    heat.move(to: p(x, 49))
                    heat.addQuadCurve(to: p(x, 13), control: p(x + 13, 30))
                    drawing.stroke(heat, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            case 4: // Talavera rosette
                for i in 0..<8 {
                    let a = Double(i) * .pi / 4
                    let b = a + .pi / 8
                    let c = a - .pi / 8
                    func radial(_ angle: Double, _ r: Double) -> CGPoint {
                        p(50 + cos(angle) * r, 50 + sin(angle) * r)
                    }
                    polygon([radial(a, 13), radial(b, 27), radial(a, 45), radial(c, 27)], opacity: 0.85)
                }
                ring(41, 41, 18, 18, 4)
            case 5: // Monarch wings
                polygon([p(48, 47), p(38, 21), p(13, 9), p(7, 27), p(15, 47), p(38, 55),
                         p(16, 62), p(20, 79), p(34, 88), p(48, 60)], opacity: 0.9)
                polygon([p(52, 47), p(62, 21), p(87, 9), p(93, 27), p(85, 47), p(62, 55),
                         p(84, 62), p(80, 79), p(66, 88), p(52, 60)], opacity: 0.9)
                line([p(50, 30), p(50, 76)], width: 5)
                for x in [19.0, 81.0] { ellipse(x - 3, 24, 6, 6, 0.45) }
            case 6: // Stepped pyramid
                polygon([p(8, 88), p(8, 79), p(19, 79), p(19, 65), p(29, 65), p(29, 52),
                         p(38, 52), p(38, 37), p(44, 37), p(44, 18), p(56, 18), p(56, 37),
                         p(62, 37), p(62, 52), p(71, 52), p(71, 65), p(81, 65), p(81, 79),
                         p(92, 79), p(92, 88)], opacity: 0.88)
                line([p(42, 84), p(47, 42), p(53, 42), p(58, 84)], width: 3, opacity: 0.5)
            case 7: // Alebrije fantasy mask
                polygon([p(19, 39), p(8, 13), p(33, 25), p(50, 15), p(67, 25), p(92, 13),
                         p(81, 39), p(86, 62), p(66, 82), p(50, 90), p(34, 82), p(14, 62)], opacity: 0.8)
                ring(24, 39, 20, 17, 4)
                ring(56, 39, 20, 17, 4)
                polygon([p(43, 62), p(57, 62), p(50, 72)])
            case 8: // Jaguar face and rosettes
                ring(15, 15, 70, 72, 5)
                ring(10, 10, 21, 23, 4)
                ring(69, 10, 21, 23, 4)
                line([p(25, 43), p(38, 47)], width: 4)
                line([p(62, 47), p(75, 43)], width: 4)
                polygon([p(42, 56), p(58, 56), p(50, 66)])
                for x in [29.0, 65.0] { ring(x, 61, 8, 8, 2) }
                line([p(50, 66), p(50, 75), p(42, 78)])
            case 9: // Quetzal crest and long tail
                ellipse(26, 16, 28, 27)
                polygon([p(27, 24), p(16, 30), p(28, 34)])
                polygon([p(37, 39), p(68, 34), p(75, 50), p(60, 62), p(84, 93),
                         p(62, 80), p(47, 59), p(31, 51)])
                line([p(49, 45), p(65, 42), p(57, 55)], width: 3, opacity: 0.45)
                ellipse(34, 23, 5, 5, 0.4)
            default: // Sun with stepped rays
                ring(30, 30, 40, 40, 5)
                ellipse(39, 39, 22, 22, 0.85)
                for i in 0..<12 {
                    let a = Double(i) * .pi / 6
                    func ray(_ r: Double) -> CGPoint { p(50 + cos(a) * r, 50 + sin(a) * r) }
                    line([ray(26), ray(i % 2 == 0 ? 44 : 37)], width: 4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
