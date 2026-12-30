import SwiftUI
import UIKit

struct ProfileView: View {
    let posts: [FeedPost]

    @AppStorage("userProfile.name") private var savedName = ""
    @AppStorage("userProfile.id") private var savedOwnerID = ""
    @AppStorage("userProfile.handle") private var savedHandle = ""
    @AppStorage("userProfile.bio") private var savedBio = ""
    @AppStorage("appearance.darkMode") private var isDarkAppearance = true
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()

    @State private var name = ""
    @State private var handle = ""
    @State private var bio = ""

    let onSave: () -> Void
    let onCancel: () -> Void

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var ownedPosts: [FeedPost] {
        posts.filter { post in
            if let ownerID = post.ownerID, !savedOwnerID.isEmpty {
                return ownerID == savedOwnerID
            }
            return post.author.localizedCaseInsensitiveCompare(savedName) == .orderedSame
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("TU ESPACIO EN LA COMUNIDAD")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.7)
                            .foregroundStyle(AppColors.oro)
                        Text(savedName.isEmpty ? "Crea tu perfil." : "Tu perfil.")
                            .font(.system(size: 34, weight: .semibold, design: .serif))
                            .tracking(-0.9)
                            .foregroundStyle(AppColors.tinta)
                        Text("Preséntate y firma las historias que compartas de México.")
                            .font(.subheadline)
                            .lineSpacing(3)
                            .foregroundStyle(AppColors.tinta.opacity(0.62))
                    }
                    .padding(.top, 14)

                    HStack(spacing: 15) {
                        ZStack {
                            Circle().fill(AppColors.verdeFondo).frame(width: 68, height: 68)
                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "✦")
                                .font(.system(size: 25, weight: .medium, design: .serif))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name.isEmpty ? "Tu nombre" : name)
                                .font(.headline)
                                .foregroundStyle(AppColors.tinta)
                            Text(handle.isEmpty ? "Tu nombre aparecerá en tus aportes" : "@\(normalizedHandle)")
                                .font(.caption)
                                .foregroundStyle(AppColors.tinta.opacity(0.58))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(18)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.linea.opacity(0.6), lineWidth: 1))

                    NavigationLink {
                        CulturalDiaryView(posts: posts)
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: "sparkles.rectangle.stack.fill")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(AppColors.oro)
                                .frame(width: 42, height: 42)
                                .background(AppColors.oro.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Mi diario cultural")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppColors.tinta)
                                Text("\(diaryCount) recuerdos · visitas y sabores")
                                    .font(.caption)
                                    .foregroundStyle(AppColors.tinta.opacity(0.56))
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppColors.tinta.opacity(0.35))
                        }
                        .padding(14)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppColors.linea.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Mis publicaciones")
                                .font(.system(size: 22, weight: .semibold, design: .serif))
                                .foregroundStyle(AppColors.tinta)
                            Spacer()
                            Text("\(ownedPosts.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppColors.tinta.opacity(0.5))
                        }
                        if ownedPosts.isEmpty {
                            Text("Tus platillos, bebidas y lugares aparecerán aquí y en la comunidad.")
                                .font(.subheadline)
                                .foregroundStyle(AppColors.tinta.opacity(0.58))
                                .padding(15)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        } else {
                            LazyVStack(spacing: 9) {
                                ForEach(ownedPosts) { post in
                                    ownedPostRow(post)
                                }
                            }
                        }
                    }

                    Toggle(isOn: $isDarkAppearance) {
                        HStack(spacing: 12) {
                            Image(systemName: isDarkAppearance ? "moon.stars.fill" : "sun.max.fill")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(AppColors.oro)
                                .frame(width: 38, height: 38)
                                .background(AppColors.oro.opacity(0.1), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Apariencia oscura")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppColors.tinta)
                                Text("Una experiencia nocturna y elegante")
                                    .font(.caption)
                                    .foregroundStyle(AppColors.tinta.opacity(0.56))
                            }
                        }
                    }
                    .tint(AppColors.verde)
                    .padding(15)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppColors.linea.opacity(0.52), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 12) {
                        fieldLabel("Nombre", note: "Obligatorio")
                        TextField("Cómo quieres que te llamemos", text: $name)
                            .textContentType(.name)
                            .textInputAutocapitalization(.words)
                            .padding(16)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))

                        fieldLabel("Usuario", note: "Opcional")
                        TextField("Tu seudónimo", text: $handle)
                            .textContentType(.nickname)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(16)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))

                        fieldLabel("Sobre ti", note: "Opcional")
                        TextField("¿Qué tradición te gustaría compartir?", text: $bio, axis: .vertical)
                            .lineLimit(3...5)
                            .padding(16)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    }

                    Label("Tu perfil se guarda solo en este dispositivo por ahora.", systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(AppColors.tinta.opacity(0.58))
                        .padding(.horizontal, 3)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Usuario")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.automatic, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: saveProfile)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                name = savedName
                handle = savedHandle
                bio = savedBio
            }
        }
        .tint(AppColors.verde)
        .presentationDragIndicator(.visible)
    }

    private var normalizedHandle: String {
        handle.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
    }

    private var diaryCount: Int { CulturalJournalStore.entries(from: journalData).count }

    private func fieldLabel(_ title: String, note: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.tinta)
            Spacer()
            Text(note).font(.caption).foregroundStyle(AppColors.tinta.opacity(0.5))
        }
        .padding(.horizontal, 3)
        .padding(.top, 5)
    }

    private func saveProfile() {
        savedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if savedOwnerID.isEmpty {
            savedOwnerID = UUID().uuidString
        }
        savedHandle = normalizedHandle
        savedBio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave()
    }

    private func ownedPostRow(_ post: FeedPost) -> some View {
        HStack(spacing: 12) {
            Group {
                if let data = post.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let imageName = post.imageName {
                    Image(imageName).resizable().scaledToFill()
                } else {
                    post.kind.accentColor.opacity(0.12)
                        .overlay(Image(systemName: post.kind.symbol).foregroundStyle(post.kind.accentColor))
                }
            }
            .frame(width: 62, height: 62)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(post.title).font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.tinta).lineLimit(1)
                Text(post.kind.title).font(.caption.weight(.medium)).foregroundStyle(post.kind.accentColor)
                Text(post.location).font(.caption2).foregroundStyle(AppColors.tinta.opacity(0.52)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private enum ProfileCollection: String {
    case posts
    case saved
}

struct ProfileTabView: View {
    let posts: [FeedPost]
    let savedPostIDs: Set<String>
    let onEditProfile: () -> Void
    let onAdd: () -> Void

    @AppStorage("userProfile.name") private var name = ""
    @AppStorage("userProfile.handle") private var handle = ""
    @AppStorage("userProfile.bio") private var bio = ""
    @AppStorage("userProfile.id") private var ownerID = ""
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()
    @State private var selectedCollection: ProfileCollection = .posts

    private var ownedPosts: [FeedPost] {
        posts.filter { post in
            if let postOwnerID = post.ownerID, !ownerID.isEmpty {
                return postOwnerID == ownerID
            }
            return post.author.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }

    private var memoriesCount: Int {
        CulturalJournalStore.entries(from: journalData).count
    }

    private var savedPosts: [FeedPost] {
        posts.filter { savedPostIDs.contains($0.id) }
    }

    private var galleryPosts: [FeedPost] {
        selectedCollection == .posts ? ownedPosts : savedPosts
    }

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 15) {
                        ZStack {
                            Circle().fill(AppColors.verdeFondo).frame(width: 76, height: 76)
                            Text(name.first.map { String($0).uppercased() } ?? "✦")
                                .font(.system(size: 28, weight: .medium, design: .serif))
                                .foregroundStyle(AppColors.crema)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(name.isEmpty ? "Tu perfil cultural" : name)
                                .font(.system(size: 25, weight: .semibold, design: .serif))
                                .foregroundStyle(AppColors.tinta)
                            if !handle.isEmpty {
                                Text("@\(handle)").font(.caption).foregroundStyle(AppColors.tinta.opacity(0.55))
                            }
                            if !bio.isEmpty {
                                Text(bio).font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.68)).lineLimit(3)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 20)

                    HStack(spacing: 0) {
                        profileStat("\(ownedPosts.count)", label: "PUBLICACIONES")
                        profileStat("\(savedPosts.count)", label: "GUARDADOS")
                        profileStat("\(memoriesCount)", label: "RECUERDOS")
                    }
                    .padding(.vertical, 15)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19, style: .continuous))

                    HStack(spacing: 10) {
                        Button(action: onEditProfile) {
                            Label(name.isEmpty ? "Crear perfil" : "Editar perfil", systemImage: "person.crop.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.tinta)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            CulturalDiaryView(posts: posts)
                        } label: {
                            Label("Mi diario", systemImage: "sparkles.rectangle.stack")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.crema)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AppColors.verdeFondo, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(alignment: .firstTextBaseline) {
                        Text(selectedCollection == .posts ? "Mis publicaciones" : "Guardados")
                            .font(.system(size: 23, weight: .semibold, design: .serif))
                            .foregroundStyle(AppColors.tinta)
                        Spacer()
                        Text("\(galleryPosts.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppColors.tinta.opacity(0.5))
                    }
                    .padding(.top, 3)

                    HStack(spacing: 8) {
                        collectionButton(.posts, title: "Publicaciones", count: ownedPosts.count, symbol: "square.grid.2x2")
                        collectionButton(.saved, title: "Guardados", count: savedPosts.count, symbol: "bookmark")
                    }

                    if galleryPosts.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            Image(systemName: selectedCollection == .posts ? "square.grid.2x2" : "bookmark")
                                .font(.system(size: 23))
                                .foregroundStyle(AppColors.oro)
                            Text(selectedCollection == .posts ? "Tu galería empieza aquí" : "Guarda historias para volver a ellas")
                                .font(.system(size: 21, weight: .semibold, design: .serif))
                                .foregroundStyle(AppColors.tinta)
                            Text(selectedCollection == .posts
                                 ? "Comparte un platillo, una bebida o un lugar y aparecerá en tu perfil, Inicio y Explorar."
                                 : "Toca el marcador de una publicación para conservarla en tu perfil.")
                                .font(.subheadline)
                                .foregroundStyle(AppColors.tinta.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(galleryPosts) { post in
                                profilePostTile(post)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Perfil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.automatic, for: .navigationBar)
            .toolbar {
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: onAdd) { Image(systemName: "plus") }
                            .accessibilityLabel("Compartir una historia")
                    }
                }
            }
        }
        .tint(AppColors.verde)
    }

    private func profileStat(_ value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(AppColors.tinta)
            Text(label).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(AppColors.tinta.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
    }

    private func collectionButton(_ collection: ProfileCollection, title: String, count: Int, symbol: String) -> some View {
        let isSelected = selectedCollection == collection
        return Button {
            withAnimation(.snappy(duration: 0.2)) { selectedCollection = collection }
        } label: {
            Label("\(title) · \(count)", systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? AppColors.crema : AppColors.tinta.opacity(0.65))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(isSelected ? AppColors.verde : AppColors.superficie, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func profilePostTile(_ post: FeedPost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let data = post.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let imageName = post.imageName {
                    Image(imageName).resizable().scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(post.kind.accentColor.opacity(0.14))
                        .overlay(Image(systemName: post.kind.symbol).font(.system(size: 25)).foregroundStyle(post.kind.accentColor))
                }
            }
            .frame(height: 155)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text(post.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.tinta)
                .lineLimit(1)
            Label(post.location.isEmpty ? post.kind.title : post.location, systemImage: "mappin.and.ellipse")
                .font(.caption2)
                .foregroundStyle(AppColors.tinta.opacity(0.54))
                .lineLimit(1)
        }
        .padding(8)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
