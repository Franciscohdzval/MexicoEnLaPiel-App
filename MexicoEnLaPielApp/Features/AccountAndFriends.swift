import SwiftUI
import UIKit
import Security
import CommonCrypto
import PhotosUI

// This credential protects the local app. It is never included in shared profiles.
enum LocalPasswordStore {
    private struct Credential: Codable {
        let salt: Data
        let hash: Data
    }

    private static let service = "com.franciscohdzval.MexicoEnLaPiel.local-password"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "local"]
    }

    private static func credential() -> Credential? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Credential.self, from: data)
    }

    static var isConfigured: Bool { credential() != nil }

    private static func derive(_ password: String, salt: Data) -> Data? {
        let bytes = Array(password.utf8)
        var output = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeBytes { passwordBuffer in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBuffer.bindMemory(to: Int8.self).baseAddress, bytes.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 210_000,
                    &output, output.count
                )
            }
        }
        return status == kCCSuccess ? Data(output) : nil
    }

    static func verify(_ password: String) -> Bool {
        guard let stored = credential(), let candidate = derive(password, salt: stored.salt),
              candidate.count == stored.hash.count else { return false }
        let difference = zip(candidate, stored.hash).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) }
        return difference == 0
    }

    static func set(_ password: String) -> Bool {
        guard password.count >= 8 else { return false }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess, let hash = derive(password, salt: salt),
              let data = try? JSONEncoder().encode(Credential(salt: salt, hash: hash)) else { return false }
        let update = [kSecValueData as String: data]
        let result = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if result == errSecSuccess { return true }
        guard result == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func remove() -> Bool {
        SecItemDelete(query as CFDictionary) == errSecSuccess
    }
}

struct LocalPasswordSettings: View {
    @State private var configured = LocalPasswordStore.isConfigured
    @State private var current = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var message = ""
    @State private var success = false
    @State private var removing = false

    var body: some View {
        Form {
            Section {
                Label(configured ? "Protección activada" : "Protección desactivada",
                      systemImage: configured ? "lock.shield.fill" : "lock.open")
                    .foregroundStyle(AppColors.verde)
                Text("Esta contraseña desbloquea la app en este dispositivo. Se guarda protegida en el llavero de iOS y no se comparte con tus amigos.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if configured {
                Section("Contraseña actual") {
                    SecureField("Contraseña actual", text: $current)
                        .textContentType(.password)
                }
            }
            Section {

                SecureField("Nueva contraseña", text: $password).textContentType(.newPassword)
                SecureField("Confirmar contraseña", text: $confirmation).textContentType(.newPassword)
                Button(configured ? "Guardar contraseña" : "Activar protección", action: save)
                    .disabled(password.count < 8 || password != confirmation || (configured && current.isEmpty))
            } header: {
                Text(configured ? "Cambiar contraseña" : "Crear contraseña")
            } footer: {
                Text("Usa al menos 8 caracteres. No existe recuperación por correo para esta contraseña local.")
            }
            if configured {
                Section {
                    Button("Desactivar protección", role: .destructive) {
                        guard LocalPasswordStore.verify(current) else { fail("La contraseña actual no es correcta."); return }
                        removing = true
                    }.disabled(current.isEmpty)
                }
            }
            if !message.isEmpty {
                Section { Text(message).foregroundStyle(success ? AppColors.verde : .red) }
            }
        }
        .navigationTitle("Contraseña")
        .confirmationDialog("¿Desactivar la protección local?", isPresented: $removing, titleVisibility: .visible) {
            Button("Desactivar", role: .destructive) {
                guard LocalPasswordStore.verify(current), LocalPasswordStore.remove() else {
                    fail("No se pudo desactivar la protección."); return
                }
                configured = false
                clearFields()
                success = true
                message = "Protección desactivada."
            }
        }
    }

    private func fail(_ text: String) { success = false; message = text }
    private func clearFields() { current = ""; password = ""; confirmation = "" }
    private func save() {
        guard password.count >= 8, password == confirmation else { fail("Revisa la nueva contraseña."); return }
        guard !configured || LocalPasswordStore.verify(current) else { fail("La contraseña actual no es correcta."); return }
        guard LocalPasswordStore.set(password) else { fail("No se pudo guardar la contraseña."); return }
        configured = true
        clearFields()
        success = true
        message = "Contraseña guardada."
    }
}

struct AccountPreferencesView: View {
    @ObservedObject private var community = RemoteCommunity.shared
    @ObservedObject private var alerts = NearbyNotificationService.shared
    @Environment(\.openURL) private var openURL
    @State private var passwordConfigured = LocalPasswordStore.isConfigured
    @State private var confirmingSignOut = false
    @State private var showingPasswordSetup = false
    let onSignOut: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { alerts.enabled },
                    set: { value in Task { await alerts.setEnabled(value) } }
                )) {
                    Label("Avisos cercanos", systemImage: "bell.badge")
                }
                Text("Recibe sugerencias de platillos, bebidas y lugares turísticos próximos a ti. Solo se usan ubicaciones concretas del catálogo.")
                    .font(.footnote).foregroundStyle(.secondary)
                if alerts.enabled && alerts.locationStatus != .authorizedAlways {
                    Button("Permitir ubicación Siempre") { alerts.requestBackgroundLocation() }
                    Text("iOS requiere permiso de ubicación Siempre para avisos en segundo plano.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !alerts.message.isEmpty {
                    Text(alerts.message).font(.footnote).foregroundStyle(.secondary)
                }
                Button("Abrir Configuración de iOS") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } header: {
                Text("Notificaciones")
            }
            Section {
                NavigationLink("Cuenta comunitaria") { RemoteAccountView() }
                if community.user != nil {
                    NavigationLink("Perfiles bloqueados") { BlockedPeopleView() }
                }
                NavigationLink("Contraseña y protección del dispositivo") { LocalPasswordSettings() }
                Button {
                    if community.user != nil || passwordConfigured { confirmingSignOut = true }
                    else { showingPasswordSetup = true }
                } label: {
                    Label("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(.red)
                }
                if community.user == nil && !passwordConfigured {
                    Text("Para volver a entrar, configura primero una contraseña local.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Cuenta")
            } footer: {
                Text("La cuenta comunitaria sincroniza tu perfil y experiencias con el servicio conectado.")
            }
            if community.user?.is_moderator == true {
                Section("Administración") {
                    NavigationLink {
                        ModerationQueueView()
                    } label: {
                        Label("Revisar publicaciones", systemImage: "checkmark.shield")
                    }
                    NavigationLink {
                        AvatarReviewQueue()
                    } label: {
                        Label("Revisar fotos de perfil", systemImage: "person.crop.circle.badge.checkmark")
                    }
                    NavigationLink {
                        SharedExperienceReviewQueue()
                    } label: {
                        Label("Revisar experiencias y fotos", systemImage: "photo.badge.checkmark")
                    }
                }
            }
            Section("Información") { CommunityLegalLinks() }
        }
        .navigationTitle("Cuenta y avisos")
        .sheet(isPresented: $showingPasswordSetup, onDismiss: {
            passwordConfigured = LocalPasswordStore.isConfigured
            if community.user != nil || passwordConfigured { confirmingSignOut = true }
        }) {
            NavigationStack {
                LocalPasswordSettings()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { showingPasswordSetup = false }
                        }
                    }
            }
        }
        .task { await alerts.refreshPermissions(); await community.refreshAccountPermissions() }
        .onAppear { passwordConfigured = LocalPasswordStore.isConfigured }
        .confirmationDialog("¿Cerrar sesión en este dispositivo?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive, action: onSignOut)
            Button("Cancelar", role: .cancel) { }
        } message: {
            Text("Tus datos se conservarán. Necesitarás tu contraseña local para volver a entrar.")
        }
    }
}

struct LocalUnlockView: View {
    let onUnlock: () -> Void
    @State private var password = ""
    @State private var failed = false
    @State private var failures = 0
    @State private var retryAfter = Date.distantPast

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let waiting = timeline.date < retryAfter
            VStack(spacing: 18) {
                Image("BrandEmblem").resizable().scaledToFill()
                    .frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                Text("México en la Piel").font(.title2.weight(.semibold))
                Text("Introduce tu contraseña para continuar.").font(.subheadline).foregroundStyle(.secondary)
                SecureField("Contraseña", text: $password)
                    .textContentType(.password)
                    .padding(15).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 15))
                    .onSubmit { if !waiting { unlock() } }
                Button("Desbloquear", action: unlock)
                    .buttonStyle(.borderedProminent).tint(AppColors.verde)
                    .disabled(password.isEmpty || waiting)
                if waiting {
                    Text("Inténtalo de nuevo en \(max(1, Int(retryAfter.timeIntervalSince(timeline.date).rounded(.up)))) s.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if failed {
                    Text("Contraseña incorrecta.").font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(24).frame(maxWidth: 420)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PremiumPageBackground().ignoresSafeArea() }
        }
    }

    private func unlock() {
        guard Date() >= retryAfter else { return }
        if LocalPasswordStore.verify(password) {
            password = ""
            onUnlock()
        } else {
            password = ""
            failed = true
            failures += 1
            if failures >= 5 { retryAfter = Date().addingTimeInterval(30); failures = 0 }
        }
    }
}

enum FriendConnections {
    static func ids(from data: Data) -> Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    static func toggled(_ id: String, in data: Data) -> Data {
        var updated = ids(from: data)
        if !updated.insert(id).inserted { updated.remove(id) }
        return (try? JSONEncoder().encode(updated)) ?? data
    }
}

struct FollowProfileButton: View {
    let profile: SharedCultureProfile
    @AppStorage("friends.following.v1") private var followingData = Data()
    @AppStorage("shared.culture.profiles.v1") private var profilesData = Data()
    @AppStorage("userProfile.id") private var ownID = ""
    private var following: Bool { FriendConnections.ids(from: followingData).contains(profile.id) }

    var body: some View {
        if RemoteCommunity.shared.posts.contains(where: { $0.ownerID == profile.id }) {
            NavigationLink {
                RemotePersonView(id: profile.id)
            } label: {
                Label("Ver perfil y seguir", systemImage: "person.crop.circle")
                    .font(.subheadline.weight(.semibold))
            }
        } else if profile.id != ownID {
            Button {
                if !following { profilesData = SharedCultureProfile.saving(profile, in: profilesData) }
                followingData = FriendConnections.toggled(profile.id, in: followingData)
            } label: {
                Label(following ? "Siguiendo" : "Seguir perfil", systemImage: following ? "checkmark" : "person.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(12)
                    .background(following ? AppColors.superficie : AppColors.verde, in: RoundedRectangle(cornerRadius: 15))
                    .foregroundStyle(following ? AppColors.tinta : AppColors.crema)
            }.buttonStyle(.plain)
        }
    }
}

struct InviteFriendsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let profile: SharedCultureProfile

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "person.2.circle.fill")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(AppColors.verde)
                    Text("Invita a tus amigos")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppColors.tinta)
                    Text("Envía tu perfil por Mensajes, AirDrop u otra app. Tus amigos pueden abrirlo en México en la Piel y seguirte en su dispositivo.")
                        .font(.subheadline).foregroundStyle(AppColors.tinta.opacity(0.7))
                    HStack(spacing: 12) {
                        ProfileAvatar(name: profile.name, data: profile.avatar, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.name).font(.headline).foregroundStyle(AppColors.tinta)
                            Text(profile.handle.isEmpty ? "Perfil cultural" : "@\(profile.handle)")
                                .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.6))
                        }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19))
                    ShareLink(item: profile, subject: Text("Mi perfil cultural"),
                              message: Text("Te invito a descubrir mi perfil en México en la Piel."),
                              preview: SharePreview("Perfil de \(profile.name)", image: Image("BrandEmblem"))) {
                        Label("Enviar invitación", systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity).padding(15)
                            .background(AppColors.verde, in: RoundedRectangle(cornerRadius: 17))
                            .foregroundStyle(AppColors.crema)
                    }
                    Text("La invitación contiene una copia de tu perfil y publicaciones. Para compartir cambios, envía una copia nueva. Tus notas privadas y contraseña quedan excluidas.")
                        .font(.footnote).foregroundStyle(AppColors.tinta.opacity(0.58))
                }.padding(22)
            }
            .background { PremiumPageBackground() }
            .navigationTitle("Invitar amigos").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

enum MexicanAvatarPreset: String, CaseIterable, Identifiable {
    case agave, talavera, sol, jaguar, cacao, monarca
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var base: Color {
        switch self {
        case .agave: return Color(red: 0.06, green: 0.24, blue: 0.22)
        case .talavera: return Color(red: 0.10, green: 0.18, blue: 0.39)
        case .sol: return Color(red: 0.40, green: 0.17, blue: 0.14)
        case .jaguar: return Color(red: 0.27, green: 0.16, blue: 0.31)
        case .cacao: return Color(red: 0.29, green: 0.17, blue: 0.15)
        case .monarca: return Color(red: 0.38, green: 0.13, blue: 0.22)
        }
    }
    var ink: Color {
        switch self {
        case .agave: return Color(red: 0.49, green: 0.82, blue: 0.70)
        case .talavera: return Color(red: 0.66, green: 0.77, blue: 0.98)
        case .sol: return Color(red: 0.98, green: 0.73, blue: 0.39)
        case .jaguar: return Color(red: 0.94, green: 0.68, blue: 0.40)
        case .cacao: return Color(red: 0.93, green: 0.65, blue: 0.43)
        case .monarca: return Color(red: 1.0, green: 0.67, blue: 0.33)
        }
    }
}

struct MexicanAvatarArt: View {
    let preset: MexicanAvatarPreset
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(colors: [preset.base.opacity(0.82), preset.base, .black.opacity(0.88)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    let k = min(size.width, size.height) / 100
                    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x*k, y: y*k) }
                    func poly(_ pts: [(CGFloat, CGFloat)], color: Color, outline: Bool = false) {
                        guard let first = pts.first else { return }
                        var path = Path()
                        path.move(to: point(first.0, first.1))
                        for p in pts.dropFirst() { path.addLine(to: point(p.0, p.1)) }
                        path.closeSubpath()
                        if outline { context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6*k, lineJoin: .round)) }
                        else { context.fill(path, with: .color(color)) }
                    }
                    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color, stroke: Bool = false) {
                        let path = Path(ellipseIn: CGRect(x: x*k, y: y*k, width: w*k, height: h*k))
                        if stroke { context.stroke(path, with: .color(c), lineWidth: 1.5*k) }
                        else { context.fill(path, with: .color(c)) }
                    }
                    let c = preset.ink
                    oval(8, 8, 84, 84, c.opacity(0.22), stroke: true)
                    switch preset {
                    case .agave:
                        for (tip, base) in [(CGPoint(x:18,y:47),CGFloat(41)), (CGPoint(x:26,y:30),46),
                                            (CGPoint(x:38,y:19),49), (CGPoint(x:50,y:13),50),
                                            (CGPoint(x:62,y:19),51), (CGPoint(x:74,y:30),54),
                                            (CGPoint(x:82,y:47),59)] {
                            poly([(base,82),(tip.x-5,tip.y+13),(tip.x,tip.y),(tip.x+5,tip.y+13)], color: c)
                        }
                        poly([(29,80),(50,86),(71,80),(50,90)], color: c.opacity(0.7))
                    case .talavera:
                        for n in 0..<8 {
                            let a = Double(n) * .pi / 4
                            func radial(_ r: Double, _ angle: Double) -> (CGFloat, CGFloat) {
                                (50 + r*cos(angle), 50 + r*sin(angle))
                            }
                            poly([radial(9,a),radial(25,a-0.20),radial(36,a),radial(25,a+0.20)], color: c)
                        }
                        oval(41,41,18,18,c); oval(46,46,8,8,preset.base)
                    case .sol:
                        for n in 0..<12 {
                            let a = Double(n)*Double.pi/6
                            func r(_ d: Double, _ t: Double) -> (CGFloat, CGFloat) { (50+d*cos(t),50+d*sin(t)) }
                            poly([r(24,a-0.13),r(38,a),r(24,a+0.13)], color: c)
                        }
                        oval(29,29,42,42,c); oval(34,34,32,32,preset.base)
                        poly([(50,38),(61,50),(50,62),(39,50)],color:c)
                    case .jaguar:
                        poly([(23,39),(23,22),(37,30),(50,26),(63,30),(77,22),(77,39),(72,62),(60,76),(50,82),(40,76),(28,62)],color:c)
                        poly([(29,40),(42,42),(46,49),(34,48)],color:preset.base)
                        poly([(71,40),(58,42),(54,49),(66,48)],color:preset.base)
                        poly([(42,58),(50,55),(58,58),(50,65)],color:preset.base)
                        poly([(38,68),(50,72),(62,68),(50,76)],color:preset.base)
                        for x in [CGFloat(32), 46, 60] { oval(x,32,5,4,preset.base) }
                    case .cacao:
                        poly([(48,16),(62,23),(71,38),(73,54),(66,70),(51,83),(37,75),(28,59),(29,40),(36,25)],color:c)
                        poly([(49,23),(42,39),(39,55),(48,75),(45,54),(49,38)],color:preset.base)
                        poly([(55,25),(61,41),(62,55),(54,75),(57,54),(54,38)],color:preset.base)
                    case .monarca:
                        poly([(48,47),(37,25),(19,22),(23,43),(37,54),(26,60),(30,74),(42,76),(49,57)],color:c)
                        poly([(52,47),(63,25),(81,22),(77,43),(63,54),(74,60),(70,74),(58,76),(51,57)],color:c)
                        poly([(26,29),(43,46),(30,38)],color:preset.base)
                        poly([(74,29),(57,46),(70,38)],color:preset.base)
                        poly([(33,62),(45,55),(37,68)],color:preset.base)
                        poly([(67,62),(55,55),(63,68)],color:preset.base)
                        oval(47,39,6,30,c)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
        }
        .accessibilityHidden(true)
    }
}

struct ProfileAvatar: View {
    let name: String
    let data: Data?
    var preset: String = "photo"
    var size: CGFloat = 68
    var body: some View {
        Group {
            if let data, let image = UIImage(data: data), preset == "photo" {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                MexicanAvatarArt(preset: MexicanAvatarPreset(rawValue: preset) ?? .agave)
            }
        }
        .frame(width: size, height: size).clipShape(Circle())
        .accessibilityLabel("Avatar de " + name)
    }

    static func resized(_ data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let ratio = min(1, 512 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.jpegData(compressionQuality: 0.8)
    }
}


private struct ModerationQueueView: View {
    @ObservedObject private var community = RemoteCommunity.shared
    @State private var posts: [RemotePost] = []
    @State private var loading = false
    @State private var error: String?

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            posts = try await community.moderationQueue()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    var body: some View {
        List {
            if loading && posts.isEmpty { ProgressView("Cargando publicaciones…") }
            if let error {
                Section {
                    Text(error).foregroundStyle(.red)
                    Button("Reintentar") { Task { await load() } }
                }
            }
            if posts.isEmpty && !loading && error == nil {
                ContentUnavailableView("Sin pendientes", systemImage: "checkmark.shield",
                                       description: Text("Las nuevas publicaciones aparecerán aquí."))
            }
            ForEach(posts, id: \.id) { post in
                NavigationLink {
                    ModerationReviewView(post: post) { await load() }
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(post.title).font(.headline)
                        Text("\(post.author) · \(post.municipality), \(post.region)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Publicaciones pendientes")
        .task { await load() }
        .refreshable { await load() }
    }
}

private struct ModerationReviewView: View {
    let post: RemotePost
    let onReviewed: () async -> Void
    @ObservedObject private var community = RemoteCommunity.shared
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var error: String?
    @State private var working = false
    @State private var confirmingReject = false
    @State private var confirmingApprove = false

    private func loadImage() async {
        do {
            let data = try await community.moderationImage(post.id)
            guard let decoded = UIImage(data: data) else {
                error = "No se pudo leer la foto."
                return
            }
            image = decoded
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func decide(approve: Bool) async {
        working = true
        defer { working = false }
        do {
            try await community.moderate(post.id, approve: approve)
            await onReviewed()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    var body: some View {
        Form {
            Section("Foto enviada") {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    ProgressView("Cargando foto…")
                    if error != nil { Button("Reintentar foto") { Task { await loadImage() } } }
                }
            }
            Section("Publicación") {
                Text(post.title).font(.headline)
                LabeledContent("Autor", value: post.author)
                LabeledContent("Ubicación", value: [post.municipality, post.region].filter { !$0.isEmpty }.joined(separator: ", "))
                Text(post.tags.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                Text(post.details).textSelection(.enabled)
                if let preparation = post.preparation, !preparation.isEmpty {
                    Text("Preparación").font(.headline)
                    Text(preparation).textSelection(.enabled)
                }
            }
            Section {
                Button("Aprobar publicación") { confirmingApprove = true }
                    .disabled(image == nil || working)
                Button("Rechazar publicación", role: .destructive) { confirmingReject = true }
                    .disabled(working)
                if let error { Text(error).foregroundStyle(.red) }
            } footer: {
                Text("Al aprobar, la publicación será visible para la comunidad.")
            }
        }
        .navigationTitle("Revisar historia")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadImage() }
        .confirmationDialog("¿Aprobar esta publicación?", isPresented: $confirmingApprove, titleVisibility: .visible) {
            Button("Aprobar") { Task { await decide(approve: true) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Rechazar esta publicación?", isPresented: $confirmingReject, titleVisibility: .visible) {
            Button("Rechazar", role: .destructive) { Task { await decide(approve: false) } }
            Button("Cancelar", role: .cancel) {}
        }
    }
}

private struct SharedExperienceReviewQueue: View {
    @State private var entries: [SharedExperience] = []
    @State private var error: String?
    @State private var loading = false

    private func load() async {
        loading = true
        defer { loading = false }
        do { entries = try await RemoteCommunity.shared.experienceQueue(); error = nil }
        catch { self.error = error.localizedDescription }
    }

    var body: some View {
        List {
            if loading && entries.isEmpty { ProgressView("Cargando…") }
            if let error {
                Text(error).foregroundStyle(.red)
                Button("Reintentar") { Task { await load() } }
            }
            if entries.isEmpty && !loading && error == nil {
                ContentUnavailableView("Sin pendientes", systemImage: "checkmark.shield")
            }
            ForEach(entries) { entry in
                NavigationLink {
                    SharedExperienceReview(entry: entry) { await load() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.author).font(.headline)
                        Text(entry.post_id).font(.caption).foregroundStyle(.secondary)
                        if entry.has_photo { Label("Foto adjunta", systemImage: "photo").font(.caption) }
                    }
                }
            }
        }
        .navigationTitle("Experiencias pendientes")
        .task { await load() }
        .refreshable { await load() }
    }
}

private struct SharedExperienceReview: View {
    let entry: SharedExperience
    let onReviewed: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var error: String?
    @State private var working = false

    private func decide(_ approve: Bool) async {
        working = true
        defer { working = false }
        do {
            try await RemoteCommunity.shared.moderateExperience(entry.id, approve: approve)
            await onReviewed()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    var body: some View {
        Form {
            Section("Experiencia") {
                LabeledContent("Autor", value: entry.author)
                LabeledContent("Elemento", value: entry.post_id)
                if let rating = entry.rating { LabeledContent("Nota", value: "\(rating)/5") }
                if let location = entry.location {
                    Text(location.displayName)
                    Text("\(location.latitude), \(location.longitude)").font(.caption).foregroundStyle(.secondary)
                }
                if !entry.message.isEmpty { Text(entry.message) }
            }
            if entry.has_photo {
                Section("Foto") {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                    } else if error == nil {
                        ProgressView("Cargando foto…")
                    }
                }
            }
            Section {
                Button("Aprobar") { Task { await decide(true) } }
                    .disabled(working || (entry.has_photo && image == nil))
                Button("Rechazar", role: .destructive) { Task { await decide(false) } }.disabled(working)
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Revisar experiencia")
        .task {
            if entry.has_photo {
                do {
                    let data = try await RemoteCommunity.shared.experienceImage(entry.id)
                    image = UIImage(data: data)
                    if image == nil { error = "No se pudo leer la foto." }
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct RemoteAvatarView: View {
    let id: String
    let preset: String?
    let version: String?
    let name: String
    var size: CGFloat = 44
    @State private var image: Data?
    var body: some View {
        ProfileAvatar(name: name, data: image, preset: preset ?? "agave", size: size)
            .task(id: id + (version ?? "")) {
                image = nil
                guard preset == "photo" else { return }
                if let data = try? await RemoteCommunity.shared.avatarImage(id, version: version ?? ""), !Task.isCancelled { image = data }
            }
    }
}

private struct AvatarReviewQueue: View {
    @State private var avatars: [AvatarReviewItem] = []
    @State private var message = ""
    var body: some View {
        List {
            if avatars.isEmpty && message.isEmpty { Text("No hay fotos pendientes.").foregroundStyle(.secondary) }
            ForEach(avatars) { item in
                NavigationLink {
                    AvatarReviewDetail(item: item) { await load() }
                } label: {
                    VStack(alignment: .leading) {
                        Text(item.name).font(.headline)
                        Text("@" + item.handle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
        .navigationTitle("Fotos de perfil")
        .task { await load() }
        .refreshable { await load() }
    }
    private func load() async {
        do { avatars = try await RemoteCommunity.shared.avatarReviewQueue(); message = "" }
        catch { message = error.localizedDescription }
    }
}

private struct AvatarReviewDetail: View {
    let item: AvatarReviewItem
    let onReviewed: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var message = ""
    @State private var busy = false
    var body: some View {
        Form {
            Section(item.name) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
                } else if message.isEmpty { ProgressView("Cargando foto…") }
            }
            Section {
                Button("Aprobar foto") { Task { await decide(true) } }.disabled(image == nil || busy)
                Button("Rechazar foto", role: .destructive) { Task { await decide(false) } }.disabled(busy)
            }
            if !message.isEmpty { Text(message).foregroundStyle(.red) }
        }
        .navigationTitle("Revisar foto")
        .task {
            do {
                let data = try await RemoteCommunity.shared.avatarReviewImage(item.id, version: item.version)
                image = UIImage(data: data)
                if image == nil { message = "No se pudo leer la foto." }
            } catch { message = error.localizedDescription }
        }
    }
    private func decide(_ approve: Bool) async {
        busy = true
        defer { busy = false }
        do {
            try await RemoteCommunity.shared.reviewAvatar(item.id, version: item.version, approve: approve)
            await onReviewed()
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
