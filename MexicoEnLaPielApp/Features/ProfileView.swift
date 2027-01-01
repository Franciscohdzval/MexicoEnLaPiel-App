import SwiftUI
import UIKit
import PhotosUI

struct ProfileView: View {
    let posts: [FeedPost]

    @AppStorage("userProfile.name") private var savedName = ""
    @AppStorage("userProfile.id") private var savedOwnerID = ""
    @AppStorage("userProfile.handle") private var savedHandle = ""
    @AppStorage("userProfile.bio") private var savedBio = ""
    @AppStorage("userProfile.city") private var savedCity = ""
    @AppStorage("userProfile.website") private var savedWebsite = ""
    @AppStorage("userProfile.email") private var savedEmail = ""
    @AppStorage("userProfile.avatar") private var savedAvatar = Data()
    @AppStorage("userProfile.avatarPreset") private var savedPreset = "mapache"
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()

    @State private var name = ""
    @State private var handle = ""
    @State private var bio = ""
    @State private var city = ""
    @State private var website = ""
    @State private var email = ""
    @State private var avatar = Data()
    @State private var avatarPreset = "mapache"
    @State private var photoError = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoLoading = false
    @State private var loadedDraft = false

    let onSave: () -> Void
    let onCancel: () -> Void

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (normalizedHandle.isEmpty || normalizedHandle.range(of: #"^[a-zA-Z0-9._]{3,30}$"#, options: .regularExpression) != nil) &&
        (website.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || Self.validWebsite(website) != nil) &&
        (email.isEmpty || (email.contains("@") && email.contains("."))) && !photoLoading &&
        ContributionModeration.textIssue(in: [name, handle, bio, city]) == nil
    }

    private static func validWebsite(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate), url.scheme?.lowercased() == "https",
              let host = url.host, host.contains(".") else { return nil }
        return url.absoluteString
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
                        Text("Crea tu perfil y comparte platillos, bebidas y lugares de México.")
                            .font(.subheadline)
                            .lineSpacing(3)
                            .foregroundStyle(AppColors.tinta.opacity(0.62))
                    }
                    .padding(.top, 14)

                    HStack(spacing: 15) {
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            ProfileAvatar(name: name, data: avatar, preset: avatarPreset)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(6).background(AppColors.verde, in: Circle())
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cambiar foto de perfil")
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
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Elegir foto de perfil", systemImage: "photo.on.rectangle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppColors.verde)

                    VStack(alignment: .leading, spacing: 14) {
                        fieldLabel("Elige tu avatar", note: "Arte mexicano")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                            ForEach(MexicanAvatarPreset.allCases) { preset in
                                Button {
                                    avatarPreset = preset.rawValue
                                    avatar = Data()
                                    photoItem = nil
                                } label: {
                                    VStack(spacing: 5) {
                                        ProfileAvatar(name: preset.title, data: nil, preset: preset.rawValue, size: 60)
                                            .overlay(Circle().stroke(avatarPreset == preset.rawValue ? AppColors.verde : .clear, lineWidth: 3).padding(-3))
                                        Text(preset.title).font(.caption.weight(.medium)).foregroundStyle(AppColors.tinta)
                                    }.frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(avatarPreset == preset.rawValue ? .isSelected : [])
                            }
                        }
                        if avatarPreset == "photo" {
                            Label("Tu foto se enviará a revisión antes de aparecer a otras personas.", systemImage: "checkmark.shield")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if photoError {
                            Text("No se pudo leer la foto. Prueba con otra imagen.").font(.footnote).foregroundStyle(.red)
                        }
                    }
                    .padding(16)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))

                    NavigationLink {
                        LocalPasswordSettings()
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(AppColors.verde)
                                .frame(width: 42, height: 42)
                                .background(AppColors.verde.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Cuenta y contraseña").font(.subheadline.weight(.semibold))
                                Text("Protección en este dispositivo").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(AppColors.tinta)
                        .padding(14).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)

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
                                Text("Mis experiencias")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppColors.tinta)
                                Text("\(diaryCount) experiencias registradas")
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

                        if !normalizedHandle.isEmpty && normalizedHandle.range(of: #"^[a-zA-Z0-9._]{3,30}$"#, options: .regularExpression) == nil {
                            Text("Usa de 3 a 30 letras, números, puntos o guiones bajos.")
                                .font(.caption).foregroundStyle(.red)
                        }
                        fieldLabel("Ciudad", note: "Visible al compartir")
                        TextField("Por ejemplo, Oaxaca", text: $city)
                            .textContentType(.addressCity)
                            .padding(16).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17))
                        fieldLabel("Sitio web", note: "Opcional")
                        TextField("https://", text: $website)
                            .textContentType(.URL).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(16).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17))
                        if !website.isEmpty && Self.validWebsite(website) == nil {
                            Text("Introduce una dirección web HTTPS válida.").font(.caption).foregroundStyle(.red)
                        }
                        if RemoteCommunity.shared.user == nil {
                            fieldLabel("Correo privado", note: "Solo en este dispositivo")
                            TextField("tu@ejemplo.com", text: $email)
                                .textContentType(.emailAddress).keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .padding(16).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17))
                        } else {
                            fieldLabel("Correo de cuenta", note: "Privado")
                            Text(RemoteCommunity.shared.user?.email ?? "").foregroundStyle(.secondary)
                        }

                        fieldLabel("Sobre ti", note: "Opcional")
                        TextField("¿Qué tradición te gustaría compartir?", text: $bio, axis: .vertical)
                            .lineLimit(3...5)
                            .padding(16)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    }

                    ModerationNotice(fields: [name, handle, bio, city])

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
                guard !loadedDraft else { return }
                loadedDraft = true
                name = savedName
                handle = savedHandle
                bio = savedBio
                city = savedCity
                website = savedWebsite
                email = savedEmail
                avatar = savedAvatar
                avatarPreset = savedPreset == "photo" ? "photo" : MexicanAvatarPreset.resolve(savedPreset).rawValue
            }
            .task(id: photoItem) {
                guard let photoItem else { return }
                photoLoading = true
                defer { photoLoading = false }
                if let data = try? await photoItem.loadTransferable(type: Data.self),
                   let resized = ProfileAvatar.resized(data), !Task.isCancelled {
                    avatar = resized
                    avatarPreset = "photo"
                    photoError = false
                } else if !Task.isCancelled {
                    photoError = true
                }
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
        guard canSave else { return }
        savedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if savedOwnerID.isEmpty {
            savedOwnerID = UUID().uuidString
        }
        savedHandle = normalizedHandle
        savedBio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        savedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
        savedWebsite = Self.validWebsite(website) ?? ""
        savedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if savedAvatar != avatar || savedPreset != avatarPreset {
            UserDefaults.standard.set(true, forKey: "userProfile.avatarDirty")
        }
        savedAvatar = avatar
        savedPreset = avatarPreset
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
                        .overlay(CulturalKindSymbol(kind: post.kind, size: 18).foregroundStyle(post.kind.accentColor))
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

private enum ProfileSection: String, CaseIterable {
    case posts = "Publicaciones"
    case discovery = "Mi progreso"
    case saved = "Guardados"

    var symbol: String {
        switch self {
        case .posts: return "square.grid.3x3"
        case .discovery: return "chart.donut"
        case .saved: return "bookmark"
        }
    }
}

struct ProfileTabView: View {
    let posts: [FeedPost]
    let savedPostIDs: Set<String>
    let onEditProfile: () -> Void
    let onAdd: () -> Void
    let onSignOut: () -> Void
    let onRecordExperience: (CulturalMemory) -> Void

    @AppStorage("userProfile.name") private var name = ""
    @AppStorage("userProfile.handle") private var handle = ""
    @AppStorage("userProfile.bio") private var bio = ""
    @AppStorage("userProfile.city") private var city = ""
    @AppStorage("userProfile.website") private var website = ""
    @AppStorage("userProfile.avatar") private var avatar = Data()
    @AppStorage("userProfile.avatarPreset") private var avatarPreset = "mapache"
    @AppStorage("userProfile.avatarDirty") private var avatarPendingSync = false
    @AppStorage("userProfile.id") private var ownerID = ""
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()
    @State private var section: ProfileSection = .posts
    @AppStorage("profile.discovery.state") private var state = "Todo México"
    @State private var selectedPost: FeedPost?
    @State private var sharingProfile: SharedCultureProfile?
    @ObservedObject private var community = RemoteCommunity.shared
    @State private var levelActivity: CulturalLevelResponse?
    @State private var levelActivityError = false

    private var achievement: CulturalAchievementProgress {
        CulturalAchievementProgress(memories: memories, activity: levelActivity)
    }

    private func loadLevelActivity() async {
        guard let id = community.user?.id else { levelActivity = nil; return }
        do {
            let activity = try await community.culturalLevelActivity()
            guard community.user?.id == id else { return }
            levelActivity = activity
            levelActivityError = false
        } catch {
            if community.user?.id == id { levelActivityError = true }
        }
    }

    private var memories: [CulturalMemory] { CulturalJournalStore.entries(from: journalData) }
    private var progress: DiscoveryProgress {
        DiscoveryProgress(posts: posts, memories: memories, state: state == "Todo México" ? nil : state)
    }
    private var ownedPosts: [FeedPost] {
        posts.filter { post in
            if let postOwnerID = post.ownerID, !ownerID.isEmpty {
                return postOwnerID == ownerID
            }
            return !name.isEmpty && post.author.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }
    private var overallProgress: DiscoveryProgress {
        DiscoveryProgress(posts: posts, memories: memories, state: nil)
    }

    private func makeSharedProfile() -> SharedCultureProfile {
        var profile = SharedCultureProfile(
            id: ownerID, name: name, handle: handle, bio: bio,
            posts: ownedPosts.map(SharedCulturePost.init),
            level: achievement.level.id,
            completion: overallProgress.fraction
        )
        profile.avatar = avatar.isEmpty ? nil : avatar
        profile.city = city.isEmpty ? nil : city
        profile.website = website.isEmpty ? nil : website
        return profile
    }

    private func prepareProfileShare() { sharingProfile = makeSharedProfile() }

    private var savedPosts: [FeedPost] { posts.filter { savedPostIDs.contains($0.id) } }
    private var gallery: [FeedPost] { section == .saved ? savedPosts : ownedPosts }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    identityHeader

                    if avatarPendingSync {
                        Label("Avatar guardado en este dispositivo. La sincronización con la comunidad está pendiente.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote)
                            .foregroundStyle(AppColors.tinta.opacity(0.7))
                    }

                    if RemoteCommunity.shared.user == nil {
                        NavigationLink {
                            RemoteAccountView()
                        } label: {
                            Label("Entrar o crear cuenta comunitaria", systemImage: "person.crop.circle.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }

                    publishButton

                    HStack(spacing: 0) {
                        identityStat(ownedPosts.count, title: "Publicaciones")
                        Rectangle().fill(AppColors.linea.opacity(0.65)).frame(width: 1, height: 34)
                        identityStat(savedPosts.count, title: "Guardados")
                        Rectangle().fill(AppColors.linea.opacity(0.65)).frame(width: 1, height: 34)
                        identityStat(memories.count, title: "Experiencias")
                    }
                    .padding(.vertical, 12)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    NavigationLink {
                        CulturalLevelsView(progress: achievement)
                    } label: {
                        CulturalLevelCard(progress: achievement)
                    }
                    .buttonStyle(.plain)
                    if levelActivityError {
                        Button("Actualizar nivel cultural") { Task { await loadLevelActivity() } }
                            .font(.footnote)
                    }

                    if #available(iOS 26.0, *) {
                        GlassEffectContainer(spacing: 10) {
                            profileActions
                        }
                        .buttonStyle(.glass)
                    } else {
                        profileActions.buttonStyle(.bordered)
                    }

                    sectionPicker

                    if section == .discovery {
                        ProfileDiscoveryDashboard(progress: progress, state: $state)
                        NavigationLink {
                            DiscoveryCatalogView(posts: posts, state: $state, onRecordExperience: onRecordExperience)
                        } label: {
                            HStack {
                                Label("Explorar mi progreso", systemImage: "map")
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            }
                            .font(.headline)
                            .foregroundStyle(AppColors.tinta)
                            .padding(16)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    } else {
                        galleryView
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Perfil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.automatic, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        ProfileFriendsHub(profile: name.isEmpty || ownerID.isEmpty ? nil : makeSharedProfile())
                    } label: {
                        Image(systemName: "person.2")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .accessibilityLabel("Mis amigos")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AccountPreferencesView(onSignOut: onSignOut)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .accessibilityLabel("Configuración")
                }
            }
            .task(id: community.user?.id) {
                levelActivity = nil
                levelActivityError = false
                await loadLevelActivity()
            }
            .onReceive(NotificationCenter.default.publisher(for: .sharedExperienceSubmitted)) { _ in
                Task { await loadLevelActivity() }
            }
            .sheet(item: $sharingProfile) { profile in
                ProfileShareSheet(profile: profile)
            }
            .sheet(item: $selectedPost, onDismiss: { Task { await loadLevelActivity() } }) { post in
                ProfilePublicationDetail(post: post, existing: memories.first { $0.postID == post.id },
                                         onRecordExperience: onRecordExperience)
            }
        }
        .tint(AppColors.verde)
    }

    @ViewBuilder private var publishButton: some View {
        let button = Button(action: onAdd) {
            Label("Aportar", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glassProminent).tint(AppColors.talaveraFondo)
        } else {
            button.buttonStyle(.borderedProminent).tint(AppColors.verdeFondo)
        }
    }

    private var profileActions: some View {
                    HStack(spacing: 10) {
                        Button(action: onEditProfile) {
                            Label(name.isEmpty ? "Crear perfil" : "Editar perfil", systemImage: "person.crop.circle")
                                .frame(maxWidth: .infinity)
                        }
                        NavigationLink {
                            CulturalDiaryView(posts: posts)
                        } label: {
                            Label("Mis descubrimientos", systemImage: "map")
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity)
                        }
                        Button(action: prepareProfileShare) {
                            Image(systemName: "square.and.arrow.up")
                                .frame(minWidth: 24)
                        }
                        .disabled(name.isEmpty || ownerID.isEmpty)
                        .accessibilityLabel("Compartir perfil")
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(AppColors.verde)

    }

    private var identityHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                ProfileBannerArtwork()
                    .frame(height: 116)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                Group {
                    if name.isEmpty {
                        Image("BrandEmblem").resizable().scaledToFill()
                            .frame(width: 68, height: 68).clipShape(Circle())
                    } else {
                        ProfileAvatar(name: name, data: avatar, preset: avatarPreset)
                    }
                }
                .overlay(Circle().stroke(AppColors.crema, lineWidth: 3))
                .padding(.leading, 14)
                .offset(y: 24)
            }
            .padding(.bottom, 26)

            Text(name.isEmpty ? "Tu perfil cultural" : name)
                .font(.system(.title, design: .rounded, weight: .bold))
                .tracking(-0.7)
                .foregroundStyle(AppColors.tinta)
                .accessibilityAddTraits(.isHeader)
            if !handle.isEmpty {
                Text("@\(handle)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppColors.verde)
            }
            if !city.isEmpty {
                Label(city, systemImage: "mappin.and.ellipse")
                    .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.6))
            }
            if !bio.isEmpty {
                Text(bio)
                    .font(.subheadline)
                    .foregroundStyle(AppColors.tinta.opacity(0.7))
                    .lineSpacing(3)
            }
        }
    }

    private var sectionPicker: some View {
        HStack(spacing: 4) {
            ForEach(ProfileSection.allCases, id: \.self) { item in
                Button {
                    withAnimation(.snappy(duration: 0.25)) { section = item }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17, weight: section == item ? .semibold : .regular))
                        Text(item.rawValue)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(section == item ? AppColors.verde : AppColors.tinta.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(section == item ? AppColors.verde.opacity(0.10) : .clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(section == item ? .isSelected : [])
            }
        }
        .padding(4)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func identityStat(_ count: Int, title: String) -> some View {
        VStack(spacing: 4) {
            Text(count.formatted())
                .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(AppColors.tinta)
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppColors.tinta.opacity(0.62))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var galleryView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(section == .saved ? "Publicaciones guardadas" : "Mis publicaciones")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppColors.tinta)
                Spacer()
                Text(gallery.count.formatted())
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AppColors.tinta.opacity(0.55))
            }
            if gallery.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: section == .saved ? "bookmark" : "square.grid.3x3")
                        .font(.title2)
                        .foregroundStyle(AppColors.verde)
                    Text(section == .saved ? "Aún no tienes publicaciones guardadas" : "Tu galería empieza aquí")
                        .font(.headline)
                        .foregroundStyle(AppColors.tinta)
                    Text(section == .saved ? "Guarda publicaciones desde Inicio para verlas aquí."
                         : "Comparte un platillo, una bebida o un lugar con tu comunidad.")
                        .font(.subheadline)
                        .foregroundStyle(AppColors.tinta.opacity(0.65))
                    if section == .posts {
                        Button("Aportar", action: onAdd)
                            .buttonStyle(.borderedProminent)
                            .tint(AppColors.verdeFondo)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                LazyVGrid(columns: columns, spacing: 5) {
                    ForEach(gallery) { post in
                        Button { selectedPost = post } label: {
                            ProfilePostImage(post: post)
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(post.title), \(post.kind.title), \(post.publicationStatus)")
                    }
                }
            }
        }
    }
}

private struct ProfileFriendsHub: View {
    let profile: SharedCultureProfile?
    @State private var invitation: SharedCultureProfile?

    var body: some View {
        List {
            Section {
                Button {
                    invitation = profile
                } label: {
                    Label("Invitar amigos", systemImage: "person.badge.plus")
                }
                .disabled(profile == nil)
                NavigationLink {
                    RemotePeopleView()
                } label: {
                    Label("Explorar personas", systemImage: "person.crop.circle.badge.plus")
                }
                NavigationLink {
                    SharedProfilesDirectory()
                } label: {
                    Label("Perfiles de amigos", systemImage: "person.2")
                }
            } footer: {
                Text(profile == nil ? "Crea tu perfil para compartir una invitación." : "Comparte tu perfil o visita los perfiles que tus amigos te enviaron.")
            }
        }
        .navigationTitle("Mis amigos")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $invitation) { InviteFriendsSheet(profile: $0) }
    }
}

struct ProfileBannerArtwork: View {
    private let ink = Color(red: 0.55, green: 0.68, blue: 0.88)

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [Color(red: 0.09, green: 0.10, blue: 0.12),
                                        Color(red: 0.12, green: 0.22, blue: 0.40),
                                        Color(red: 0.10, green: 0.14, blue: 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    let center = CGPoint(x: size.width - 54, y: size.height * 0.55)
                    for index in 0..<12 {
                        let radius = CGFloat(18 + index * 12)
                        let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                          width: radius * 2, height: radius * 2))
                        context.stroke(ring, with: .color(ink.opacity(index.isMultiple(of: 3) ? 0.27 : 0.12)), lineWidth: 0.8)
                    }
                    // Stepped fretwork inspired by the stone ornament at Mitla.
                    let unit: CGFloat = 24
                    for row in 0..<Int(ceil(size.height / unit)) {
                        for column in 0..<Int(ceil(size.width / unit)) {
                            let x = CGFloat(column) * unit + (row.isMultiple(of: 2) ? 0 : 12)
                            let y = CGFloat(row) * unit
                            let fret = Path { path in
                                path.move(to: CGPoint(x: x, y: y + 13))
                                path.addLine(to: CGPoint(x: x + 5, y: y + 13))
                                path.addLine(to: CGPoint(x: x + 5, y: y + 8))
                                path.addLine(to: CGPoint(x: x + 10, y: y + 8))
                                path.addLine(to: CGPoint(x: x + 10, y: y + 3))
                                path.addLine(to: CGPoint(x: x + 15, y: y + 3))
                                path.addLine(to: CGPoint(x: x + 15, y: y + 8))
                                path.addLine(to: CGPoint(x: x + 20, y: y + 8))
                                path.addLine(to: CGPoint(x: x + 20, y: y + 13))
                            }
                            context.stroke(fret, with: .color(ink.opacity(0.13)), lineWidth: 0.8)
                        }
                    }
                }
                .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
                AgaveEmblem()
                    .frame(width: 91, height: 91)
                    .padding(.trailing, max(20, geometry.size.width * 0.09))
                    .shadow(color: AgaveEmblem.jade.opacity(0.16), radius: 12)
            }
        }
        .accessibilityHidden(true)
    }
}

private enum DiscoveryColors {
    static func color(_ kind: ContributionKind) -> Color {
        switch kind {
        case .recipe: return AppColors.barro
        case .place: return AppColors.jade
        case .drink: return AppColors.maiz
        }
    }
}

private struct DiscoveryPreview: View {
    let progress: DiscoveryProgress
    let state: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(AppColors.linea.opacity(0.55), lineWidth: 6)
                if progress.fraction > 0 {
                    Circle().trim(from: 0, to: progress.fraction)
                        .stroke(AppColors.verde, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(progress.total == 0 ? "—" : progress.fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(AppColors.tinta)
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 4) {
                Text("Mi descubrimiento")
                    .font(.headline)
                    .foregroundStyle(AppColors.tinta)
                Text("\(progress.completed) de \(progress.total) · \(state)")
                    .font(.caption)
                    .foregroundStyle(AppColors.tinta.opacity(0.65))
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppColors.verde)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppColors.linea.opacity(0.55), lineWidth: 1))
    }
}

private struct ProfileDiscoveryDashboard: View {
    let progress: DiscoveryProgress
    @Binding var state: String

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("MI MAPA CULTURAL")
                        .font(.caption2.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(AppColors.verde)
                    Text("Mi progreso")
                        .font(.title2.weight(.bold))
                        .tracking(-0.5)
                        .foregroundStyle(AppColors.tinta)
                }
                Spacer(minLength: 4)
                Menu {
                    Picker("Estado", selection: $state) {
                        Text("Todo México").tag("Todo México")
                        ForEach(MexicanStates.names, id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    Label(state, systemImage: "mappin.and.ellipse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColors.tinta)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(AppColors.superficieElevada, in: Capsule())
                }
                .accessibilityLabel("Estado seleccionado, \(state)")
            }

            DiscoveryRings(progress: progress)
                .frame(width: 178, height: 178)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityHidden(true)

            VStack(spacing: 15) {
                ForEach(ContributionKind.allCases) { kind in
                    let count = progress.discovered(kind)
                    let total = progress.available(kind).count
                    let fraction = progress.fraction(kind)
                    VStack(spacing: 7) {
                        HStack(spacing: 9) {
                            CulturalCategoryIcon(kind: kind, size: 19)
                                .foregroundStyle(DiscoveryColors.color(kind))
                            Text(kind.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.tinta)
                            Spacer()
                            Text("\(count) / \(total)")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(AppColors.tinta.opacity(0.58))
                            Text(total == 0 ? "—" : fraction.formatted(.percent.precision(.fractionLength(0))))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(AppColors.tinta)
                                .frame(minWidth: 40, alignment: .trailing)
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(AppColors.linea.opacity(0.5))
                                Capsule().fill(DiscoveryColors.color(kind).gradient)
                                    .frame(width: geometry.size.width * fraction)
                            }
                        }
                        .frame(height: 6)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(kind.title), \(count) de \(total), \(total == 0 ? "sin datos" : fraction.formatted(.percent.precision(.fractionLength(0))))")
                }
            }
            Text("El progreso se calcula sobre las publicaciones disponibles en la app para el estado seleccionado.")
                .font(.footnote)
                .foregroundStyle(AppColors.tinta.opacity(0.60))
                .lineSpacing(2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(LinearGradient(colors: [AppColors.superficieElevada, AppColors.superficie],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .strokeBorder(LinearGradient(colors: [AppColors.verde.opacity(0.4), AppColors.linea.opacity(0.5)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

private struct DiscoveryRings: View {
    let progress: DiscoveryProgress

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [AppColors.verde.opacity(0.16), .clear],
                                     center: .center, startRadius: 10, endRadius: 89))
            ForEach(Array(ContributionKind.allCases.enumerated()), id: \.element.id) { index, kind in
                let inset = CGFloat(index) * 15 + 5
                Circle()
                    .stroke(DiscoveryColors.color(kind).opacity(0.15), lineWidth: 10)
                    .padding(inset)
                if progress.fraction(kind) > 0 {
                    Circle()
                        .trim(from: 0, to: progress.fraction(kind))
                        .stroke(DiscoveryColors.color(kind).gradient,
                                style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset)
                }
            }
            VStack(spacing: 3) {
                Text(progress.total == 0 ? "—" : progress.fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 27, weight: .bold, design: .rounded).monospacedDigit())
                    .tracking(-0.8)
                    .foregroundStyle(AppColors.tinta)
                Text("Total")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppColors.tinta.opacity(0.60))
            }
        }
        .animation(.easeInOut(duration: 0.35), value: progress.fraction)
    }
}

private struct DiscoveryCatalogView: View {
    let posts: [FeedPost]
    @Binding var state: String
    let onRecordExperience: (CulturalMemory) -> Void
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()
    @State private var kind: ContributionKind?
    @State private var showCompleted = false
    @State private var selectedPost: FeedPost?

    private var progress: DiscoveryProgress {
        DiscoveryProgress(posts: posts, memories: CulturalJournalStore.entries(from: journalData),
                          state: state == "Todo México" ? nil : state)
    }
    private var results: [FeedPost] {
        ContributionKind.allCases.filter { kind == nil || $0 == kind }
            .flatMap { progress.available($0) }
            .filter { (progress.memory(for: $0) != nil) == showCompleted }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Estado", selection: $state) {
                    Text("Todo México").tag("Todo México")
                    ForEach(MexicanStates.names, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("Progreso", selection: $showCompleted) {
                    Text("Por descubrir").tag(false)
                    Text("Descubiertos").tag(true)
                }
                .pickerStyle(.segmented)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        catalogFilter("Todo", value: nil)
                        ForEach(ContributionKind.allCases) { item in
                            catalogFilter(item.title, value: item)
                        }
                    }
                }
                if results.isEmpty {
                    ContentUnavailableView(showCompleted ? "Sin experiencias registradas" : "No hay pendientes",
                                           systemImage: showCompleted ? "book.closed" : "checkmark.circle",
                                           description: Text("Cambia el estado o la categoría para ver más opciones."))
                }
                ForEach(results) { post in
                    Button { selectedPost = post } label: {
                        HStack(spacing: 12) {
                            ProfilePostImage(post: post)
                                .frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(post.title).font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.tinta)
                                Text(progress.location(for: post)?.displayName ?? (post.hasBroadCoverage ? state : post.location))
                                    .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.6))
                            }
                            Spacer(minLength: 0)
                            Image(systemName: showCompleted ? "checkmark.circle.fill" : "plus.circle")
                                .foregroundStyle(AppColors.verde)
                        }
                        .padding(10)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background { PremiumPageBackground() }
        .navigationTitle("Mi recorrido")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedPost) { post in
            let place = progress.location(for: post)
            ExperienceRatingSheet(post: post,
                                  locationOverride: post.hasBroadCoverage ? progress.state : place?.displayName,
                                  locationID: place?.id,
                                  existing: progress.memory(for: post),
                                  onSave: onRecordExperience)
        }
    }

    private func catalogFilter(_ title: String, value: ContributionKind?) -> some View {
        Button { kind = value } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(kind == value ? .white : AppColors.tinta.opacity(0.72))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .culturalControlGlass(selected: kind == value)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }
}

private struct ProfilePostImage: View {
    let post: FeedPost

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let data = post.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let name = post.imageName {
                    Image(name).resizable().scaledToFill()
                } else {
                    ZStack {
                        Rectangle().fill(post.kind.accentColor.gradient)
                        CulturalCategoryIcon(kind: post.kind, size: 32).foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

private struct ProfilePublicationDetail: View {
    let post: FeedPost
    let existing: CulturalMemory?
    let onRecordExperience: (CulturalMemory) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var recording = false
    @State private var deleting = false
    @State private var error: String?
    @State private var confirmed = false
    @State private var confirming = false
    private var communityUserID: String? { RemoteCommunity.shared.user?.id }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ProfilePostImage(post: post)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Text(post.kind.title.uppercased())
                        .font(.caption.weight(.bold))
                        .tracking(1.4)
                        .foregroundStyle(AppColors.verde)
                    Text(post.title).font(.largeTitle.weight(.bold)).foregroundStyle(AppColors.tinta)
                    if post.publicationStatus == "pending" {
                        Label("Pendiente de revisión", systemImage: "clock").foregroundStyle(AppColors.oro)
                    } else if post.publicationStatus == "rejected" {
                        Label("Rechazada. Puedes eliminarla y volver a enviarla.", systemImage: "exclamationmark.circle").foregroundStyle(.red)
                    } else if post.publicationStatus == "local" {
                        Text("Solo en este dispositivo").foregroundStyle(.secondary)
                    }
                    if !post.location.isEmpty {
                        Label(post.location, systemImage: "mappin.and.ellipse")
                            .font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.65))
                    }
                    CulturalStorySections(kind: post.kind, history: post.details, preparation: post.preparation)
                    Text("Por \(post.author)").font(.footnote).foregroundStyle(AppColors.tinta.opacity(0.6))
                    if post.ownerID == communityUserID && communityUserID != nil && post.publicationStatus == "published" && !post.experienceConfirmed && !confirmed {
                        Button {
                            confirming = true
                            Task {
                                do {
                                    try await RemoteCommunity.shared.confirmExperience(post.id)
                                    confirmed = true
                                } catch { self.error = error.localizedDescription }
                                confirming = false
                            }
                        } label: {
                            Label(post.kind == .place ? "Confirmar que lo visité" : "Confirmar que lo probé", systemImage: "checkmark.seal")
                        }
                        .buttonStyle(.bordered)
                        .disabled(confirming)
                    }
                    HStack {
                        Button { recording = true } label: {
                            Label(existing == nil ? "Registrar experiencia" : "Actualizar experiencia", systemImage: "star")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppColors.verdeFondo)
                        ShareLink(item: "\(post.title) · \(post.location)\n\(post.details)\n\(post.preparation ?? "")") {
                            Label("Compartir", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding(20)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Publicación")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } }
                if post.ownerID != nil && post.ownerID == RemoteCommunity.shared.user?.id && !post.id.hasPrefix("local-") {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Eliminar", role: .destructive) { deleting = true }
                    }
                }
            }
            .confirmationDialog("¿Eliminar esta publicación?", isPresented: $deleting) {
                Button("Eliminar", role: .destructive) {
                    Task {
                        do { try await RemoteCommunity.shared.deletePost(post.id); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("No se pudo completar la acción", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("Aceptar", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .sheet(isPresented: $recording) {
                ExperienceRatingSheet(post: post, existing: existing, onSave: onRecordExperience)
            }
        }
    }
}
