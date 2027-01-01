import SwiftUI
import Security
import UIKit

private enum SessionKeychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.franciscohdzval.MexicoEnLaPiel.community",
        kSecAttrAccount as String: "session"
    ]
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func write(_ token: String?) {
        SecItemDelete(query as CFDictionary)
        guard let token else { return }
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

struct RemoteUser: Codable {
    let id: String
    let email: String
    let name: String
    let handle: String
    let bio: String
    let city: String
    let website: String
    let is_moderator: Bool?
    let avatar_preset: String?
    let avatar_version: String?
    let avatar_pending: Bool?
}

struct CulturalLevelResponse: Decodable {
    let original_ids: [String]
    let experience_ids: [String]
}

struct RemotePost: Decodable {
    let id: String
    let kind: String
    let title: String
    let region: String
    let municipality: String
    let author: String
    let owner_id: String
    let details: String
    let preparation: String?
    let tags: [String]
    let locations: [CulturalPlace]
    let macroregions: [String]
    let nationwide: Bool
    let status: String
    let created: Int
    let sponsored: Bool
    let sponsor_url: String?
    let author_avatar: String?
    let author_avatar_version: String?
    let source_reference: String?
    let community_attribution: String?
    let cultural_review: Bool?
    let rights_confirmed: Bool?
    let experience_confirmed: Bool?
}

extension FeedPost {
    init(remote: RemotePost, image: Data?) {
        id = remote.id
        kind = ContributionKind(rawValue: remote.kind) ?? .recipe
        title = remote.title
        region = remote.region
        municipality = remote.municipality
        author = remote.author
        details = remote.details
        preparation = remote.preparation
        photoData = image
        imageName = nil
        tags = CulturalKeyword.displayTags(remote.tags, kind: kind, title: title, details: details)
        ownerID = remote.owner_id
        isNationwide = remote.nationwide
        macroregions = remote.macroregions.compactMap(MexicoMacroregion.init(rawValue:))
        publishedAt = Date(timeIntervalSince1970: Double(remote.created))
        if let first = remote.locations.first {
            latitude = first.latitude
            longitude = first.longitude
        } else {
            latitude = nil
            longitude = nil
        }
        let postID = remote.id
        if !macroregions.isEmpty {
            mapLocations = macroregions.map { area in
                CulturalPlace(id: "\(postID)-region-\(area.rawValue)", municipality: area.title + " de México",
                              region: "Zona aproximada", latitude: area.coordinate.latitude, longitude: area.coordinate.longitude)
            }
        } else if isNationwide {
            mapLocations = [CulturalPlace(id: "\(postID)-nationwide", municipality: "Todo México",
                                          region: "", latitude: 23.6345, longitude: -102.5528)]
        } else {
            mapLocations = remote.locations
        }
        if isNationwide || !macroregions.isEmpty {
            let existing = Set(mapLocations.map(\.id))
            mapLocations += remote.locations.filter { !existing.contains($0.id) }
        }
        publicationStatus = remote.status
        experienceConfirmed = remote.experience_confirmed == true
        sponsored = remote.sponsored
        sponsorURL = remote.sponsor_url
        authorAvatarPreset = remote.author_avatar
        authorAvatarVersion = remote.author_avatar_version
        sourceReference = remote.source_reference
        communityAttribution = remote.community_attribution
    }
}

struct SharedExperience: Decodable, Identifiable {
    let id: String
    let post_id: String
    let author: String
    let handle: String
    let message: String
    let rating: Int?
    let location: CulturalPlace?
    let has_photo: Bool
    let status: String
    let created: Int
    let is_origin: Bool?
}
struct SharedLocation: Decodable {
    let post_id: String
    let location: CulturalPlace
}
struct CommunityRatingSummary: Decodable {
    let post_id: String
    let average: Double
    let count: Int
    let locations: [CommunityLocationRating]
}
struct CommunityLocationRating: Decodable {
    let location: CulturalPlace
    let average: Double
    let count: Int
}
private struct RatingSummariesResponse: Decodable { let ratings: [CommunityRatingSummary] }
private struct ExperiencesResponse: Decodable { let experiences: [SharedExperience] }
private struct PersonalExperiencesPage: Decodable {
    let experiences: [SharedExperience]
    let next_offset: Int?
}
private struct SharedLocationsResponse: Decodable { let locations: [SharedLocation] }
private struct ExperienceResponse: Decodable { let experience: SharedExperience }

private struct APIErrorResponse: Decodable { let error: String }
private struct AuthResponse: Decodable { let token: String; let user: RemoteUser; let state: [String: String]? }
private struct MeResponse: Decodable { let user: RemoteUser; let state: [String: String]? }
private struct PostsResponse: Decodable { let posts: [RemotePost] }
private struct DiscoveryPage: Decodable { let posts: [RemotePost]; let next_cursor: String? }
struct CommunityDiscoveryPage { let posts: [FeedPost]; let nextCursor: String? }
private struct PostResponse: Decodable { let post: RemotePost }
struct DuplicateMatch: Decodable, Identifiable {
    let id: String
    let kind: String
    let title: String
    let region: String
    let municipality: String
    let status: String
    let exact: Bool
}
private struct DuplicateResponse: Decodable { let matches: [DuplicateMatch] }
private struct EngagementResponse: Decodable { let counts: [String: Int]; let liked: [String] }
struct RemotePerson: Decodable, Identifiable {
    let id: String
    let name: String
    let handle: String
    let bio: String
    let city: String
    let website: String
    var following: Bool
    let avatar_preset: String?
    let avatar_version: String?
}
struct AvatarReviewItem: Decodable, Identifiable {
    let id: String
    let name: String
    let handle: String
    let version: String
}
private struct AvatarReviewResponse: Decodable { let avatars: [AvatarReviewItem] }
private struct PeopleResponse: Decodable { let users: [RemotePerson] }
private struct PersonResponse: Decodable { let person: RemotePerson }
private struct EmptyResponse: Decodable {}
private struct CommentResponse: Decodable {
    struct Item: Decodable { let id: String; let author: String; let message: String; let created: Int }
    let comments: [Item]
}

enum CommunitySessionState: String {
    case checking, signedOut, signedIn, unavailable
}

@MainActor
final class RemoteCommunity: ObservableObject {
    static let shared = RemoteCommunity()
    @Published private(set) var user: RemoteUser?
    @Published private(set) var sessionState: CommunitySessionState = .checking
    private var checkingSession = false
    @Published private(set) var posts: [FeedPost] = []
    @Published private(set) var sharedLocations: [SharedLocation] = []
    @Published private(set) var counts: [String: Int] = [:]
    @Published private(set) var ratingSummaries: [String: CommunityRatingSummary] = [:]
    @Published private(set) var liked: Set<String> = []
    @Published private(set) var connectionMessage = ""
    @Published private(set) var isConnected = false
    @Published private(set) var baseURL: URL?
    private var token = SessionKeychain.read()
    private var images: [String: Data] = [:]
    private var stateTask: Task<Void, Never>?

    private init() {
        let configured = Bundle.main.object(forInfoDictionaryKey: "CommunityAPIBaseURL") as? String ?? ""
        #if DEBUG
        let saved = UserDefaults.standard.string(forKey: "community.apiURL") ?? configured
        baseURL = Self.validURL(saved) ?? URL(string: "https://mexicoenlapiel.alwaysdata.net")
        #else
        // Release builds must explicitly select their HTTPS service.
        baseURL = Self.validURL(configured)
        #endif
    }

    private static func validURL(_ value: String) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        if url.scheme == "https", !host.isEmpty { return url }
        #if DEBUG
        if url.scheme == "http" && ["127.0.0.1", "localhost"].contains(host) { return url }
        #endif
        return nil
    }

    func setURL(_ value: String) throws {
        guard let url = Self.validURL(value) else { throw failure("Usa una URL HTTPS válida.") }
        guard url != baseURL else { return }
        clearSession()
        baseURL = url
        UserDefaults.standard.set(url.absoluteString, forKey: "community.apiURL")
        posts = []; counts = [:]; ratingSummaries = [:]; liked = []; images = [:]
        isConnected = false
    }

    private func failure(_ text: String, code: Int = 1) -> NSError {
        NSError(domain: "MexicoCommunity", code: code, userInfo: [NSLocalizedDescriptionKey: text])
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, query: [URLQueryItem] = [], timeout: TimeInterval = 20) async throws -> Data {
        guard let baseURL else { throw failure("Configura la dirección HTTPS del servicio comunitario.") }
        let endpoint = baseURL.appendingPathComponent(String(path.drop(while: { $0 == "/" })))
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw failure("Dirección inválida.") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        let requestToken = token
        if let requestToken { req.setValue("Bearer " + requestToken, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch let error as URLError {
            switch error.code {
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .timedOut, .notConnectedToInternet:
                throw failure("No se pudo conectar al servidor comunitario. Comprueba que esté iniciado y que la dirección sea correcta.")
            default:
                throw failure("No se pudo establecer una conexión segura con el servidor. " + error.localizedDescription)
            }
        }
        guard let http = response as? HTTPURLResponse else { throw failure("Respuesta inválida.") }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401, let requestToken, token == requestToken, !path.hasPrefix("/v1/auth/") {
                expireSession()
            }
            let message = (try? JSONDecoder().decode(APIErrorResponse.self, from: data).error) ?? "No se pudo completar la solicitud."
            throw failure(message, code: http.statusCode)
        }
        return data
    }

    private func json<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET",
                                    body: [String: Any]? = nil) async throws -> T {
        try JSONDecoder().decode(type, from: await request(path, method: method, body: body))
    }

    func refreshAccountPermissions() async {
        guard token != nil else { return }
        if let response = try? await json(MeResponse.self, "/v1/me") { user = response.user }
    }

    func avatarReviewQueue() async throws -> [AvatarReviewItem] {
        try await json(AvatarReviewResponse.self, "/v1/moderation/avatars").avatars
    }

    func avatarReviewImage(_ id: String, version: String) async throws -> Data {
        try await request("/v1/moderation/avatars/\(id)/image", query: [URLQueryItem(name: "version", value: version)])
    }

    func reviewAvatar(_ id: String, version: String, approve: Bool) async throws {
        _ = try await request("/v1/moderation/avatars/\(id)/decision", method: "POST",
                              body: ["decision": approve ? "approve" : "reject", "version": version])
    }

    func moderationQueue() async throws -> [RemotePost] {
        try await json(PostsResponse.self, "/v1/moderation/posts").posts
    }

    func moderationImage(_ id: String) async throws -> Data {
        try await request("/v1/moderation/posts/\(id)/image")
    }

    func moderate(_ id: String, approve: Bool, culturalConfirmed: Bool = false) async throws {
        _ = try await request("/v1/moderation/posts/\(id)/decision", method: "POST",
                              body: ["decision": approve ? "approve" : "reject", "cultural_review_confirmed": culturalConfirmed])
        await refresh()
    }

    func checkConnection() async throws {
        struct Health: Decodable { let ok: Bool }
        let data = try await request("/health", timeout: 5)
        guard (try? JSONDecoder().decode(Health.self, from: data).ok) == true else {
            throw failure("La dirección no corresponde al servicio de México en la Piel.")
        }
    }

    func start() async {
        guard !checkingSession else { return }
        guard let currentToken = token else {
            user = nil
            sessionState = .signedOut
            await refresh()
            return
        }
        checkingSession = true
        defer { checkingSession = false }
        if user == nil { sessionState = .checking }
        do {
            let response = try await json(MeResponse.self, "/v1/me")
            guard token == currentToken else { return }
            prepareLocalState(for: response.user.id)
            user = response.user
            applyProfile(response.user)
            sessionState = .signedIn
            await refreshOwnAvatar()
            await refresh()
        } catch {
            guard token == currentToken else { return }
            user = nil
            let nsError = error as NSError
            if nsError.domain == "MexicoCommunity" && nsError.code == 401 {
                token = nil
                SessionKeychain.write(nil)
                sessionState = .signedOut
            } else {
                // A network outage leaves the stored session available for retry.
                sessionState = .unavailable
                connectionMessage = error.localizedDescription
            }
        }
    }

    func refresh() async {
        guard sessionState == .signedIn || sessionState == .signedOut else { return }
        let currentToken = token
        if currentToken != nil && UserDefaults.standard.bool(forKey: "userProfile.avatarDirty") {
            try? await syncProfile()
        }
        do {
            let remote = try await json(PostsResponse.self, "/v1/posts")
            let engagement = try await json(EngagementResponse.self, "/v1/engagement")
            guard token == currentToken else { return }
            let ids = Set(remote.posts.map(\.id))
            images = images.filter { ids.contains($0.key) }
            posts = remote.posts.map { FeedPost(remote: $0, image: images[$0.id]) }
            let locations = (try? await json(SharedLocationsResponse.self, "/v1/experiences/locations").locations) ?? []
            guard token == currentToken else { return }
            sharedLocations = locations
            counts = engagement.counts
            liked = Set(engagement.liked)
            // Older servers can omit this endpoint during a staged rollout.
            let ratings = try? await json(RatingSummariesResponse.self, "/v1/ratings/summary")
            guard token == currentToken else { return }
            ratingSummaries = Dictionary((ratings?.ratings ?? []).map { ($0.post_id, $0) }, uniquingKeysWith: { first, _ in first })
            isConnected = true
            connectionMessage = ""
            for batchStart in stride(from: 0, to: remote.posts.count, by: 6) {
                let batch = Array(remote.posts[batchStart..<min(batchStart + 6, remote.posts.count)])
                let missing = batch.filter { images[$0.id] == nil }.map(\.id)
                let downloads = await withTaskGroup(of: (String, Data?).self) { group in
                    for id in missing {
                        group.addTask { [self] in (id, try? await request("/v1/posts/\(id)/image")) }
                    }
                    var result: [String: Data] = [:]
                    for await (id, data) in group { if let data { result[id] = data } }
                    return result
                }
                guard token == currentToken else { return }
                images.merge(downloads) { _, new in new }
                if !downloads.isEmpty {
                    posts = remote.posts.map { FeedPost(remote: $0, image: images[$0.id]) }
                }
            }
        } catch {
            isConnected = false
            connectionMessage = "Servicio no disponible. " + error.localizedDescription
        }
    }

    func authenticate(email: String, password: String, name: String?, handle: String?) async throws {
        var body: [String: Any] = ["email": email, "password": password]
        if let name, let handle { body["name"] = name; body["handle"] = handle }
        let response = try await json(AuthResponse.self, name == nil ? "/v1/auth/login" : "/v1/auth/register",
                                      method: "POST", body: body)
        let defaults = UserDefaults.standard
        prepareLocalState(for: response.user.id)
        posts = []; sharedLocations = []; counts = [:]; ratingSummaries = [:]; liked = []; images = [:]
        token = response.token
        SessionKeychain.write(token)
        user = response.user
        sessionState = .signedIn
        applyProfile(response.user)
        let localJournal = CulturalJournalStore.entries(from: defaults.data(forKey: "userProfile.culturalJournal.v1") ?? Data())
        let remoteJournal = CulturalJournalStore.entries(from: Data(base64Encoded: response.state?["journal"] ?? "") ?? Data())
        let merged = localJournal.reduce(remoteJournal) { CulturalJournalStore.upserting($1, into: $0) }
        defaults.set(CulturalJournalStore.encoded(merged), forKey: "userProfile.culturalJournal.v1")
        let localSaved = (try? JSONDecoder().decode(Set<String>.self, from: defaults.data(forKey: "saved.postIDs.v1") ?? Data())) ?? []
        let remoteSaved = (try? JSONDecoder().decode(Set<String>.self, from: Data(base64Encoded: response.state?["saved"] ?? "") ?? Data())) ?? []
        defaults.set((try? JSONEncoder().encode(localSaved.union(remoteSaved))) ?? Data(), forKey: "saved.postIDs.v1")
        schedulePrivateState()
        Task { await refreshOwnAvatar(); await refresh() }
    }

    func restoreProfile() {
        // A failed profile request must not discard the avatar chosen locally.
        if let user { applyProfile(user) }
        Task { await refreshOwnAvatar() }
    }

    private func applyProfile(_ user: RemoteUser) {
        let d = UserDefaults.standard
        d.set(user.id, forKey: "userProfile.id")
        d.set(user.name, forKey: "userProfile.name")
        d.set(user.handle, forKey: "userProfile.handle")
        d.set(user.bio, forKey: "userProfile.bio")
        d.set(user.city, forKey: "userProfile.city")
        d.set(user.website, forKey: "userProfile.website")
        d.set(user.email, forKey: "userProfile.email")
        // Keep a locally selected avatar until the server confirms it.
        if d.bool(forKey: "userProfile.avatarDirty") { return }
        d.set(user.avatar_preset ?? "mapache", forKey: "userProfile.avatarPreset")
        if user.avatar_preset != "photo" { d.removeObject(forKey: "userProfile.avatar") }
    }

    private func refreshOwnAvatar() async {
        guard !UserDefaults.standard.bool(forKey: "userProfile.avatarDirty"),
              let current = user, current.avatar_preset == "photo" else { return }
        guard let data = try? await request("/v1/users/\(current.id)/avatar"),
              user?.id == current.id, user?.avatar_version == current.avatar_version else { return }
        UserDefaults.standard.set(data, forKey: "userProfile.avatar")
    }

    private var avatarCache: [String: Data] = [:]
    func avatarImage(_ id: String, version: String = "") async throws -> Data {
        let key = id + ":" + version
        if !version.isEmpty, let cached = avatarCache[key] { return cached }
        let data = try await request("/v1/users/\(id)/avatar")
        if !version.isEmpty {
            if avatarCache.count >= 200 { avatarCache.removeAll() }
            avatarCache[key] = data
        }
        return data
    }

    func syncProfile() async throws {
        guard user != nil else { return }
        let d = UserDefaults.standard
        let localHandle = d.string(forKey: "userProfile.handle") ?? ""
        var body: [String: Any] = ["name": d.string(forKey: "userProfile.name") ?? "",
                    "handle": localHandle.isEmpty ? (user?.handle ?? "") : localHandle,
                    "bio": d.string(forKey: "userProfile.bio") ?? "",
                    "city": d.string(forKey: "userProfile.city") ?? "",
                    "website": d.string(forKey: "userProfile.website") ?? ""]
        let requestedPreset = d.bool(forKey: "userProfile.avatarDirty")
            ? (d.string(forKey: "userProfile.avatarPreset") ?? "mapache") : nil
        let requestedPhoto = requestedPreset == "photo" ? d.data(forKey: "userProfile.avatar") : nil
        if let preset = requestedPreset {
            body["avatar_preset"] = preset
            if preset == "photo" {
                body["avatar_photo"] = (requestedPhoto ?? Data()).base64EncodedString()
            }
        }
        let response: MeResponse
        do {
            response = try await json(MeResponse.self, "/v1/me", method: "PATCH", body: body)
        } catch {
            let failure = error as NSError
            // Older servers do not recognize the animal presets. Save other
            // profile fields and retry the avatar when the server is updated.
            guard body["avatar_preset"] != nil, failure.domain == "MexicoCommunity",
                  failure.code == 400, failure.localizedDescription == "Avatar inválido." else { throw error }
            body.removeValue(forKey: "avatar_preset")
            body.removeValue(forKey: "avatar_photo")
            response = try await json(MeResponse.self, "/v1/me", method: "PATCH", body: body)
        }
        // Older deployments may return 200 while ignoring avatar fields. Only
        // clear the local selection when the server confirms the same choice.
        if let requestedPreset, response.user.avatar_preset == requestedPreset,
           d.string(forKey: "userProfile.avatarPreset") == requestedPreset,
           (requestedPreset != "photo" || d.data(forKey: "userProfile.avatar") == requestedPhoto) {
            d.removeObject(forKey: "userProfile.avatarDirty")
        }
        user = response.user
        applyProfile(response.user)
    }

    func schedulePrivateState() {
        guard user != nil else { return }
        stateTask?.cancel()
        stateTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, user != nil else { return }
            let d = UserDefaults.standard
            let body = ["journal": (d.data(forKey: "userProfile.culturalJournal.v1") ?? Data()).base64EncodedString(),
                        "saved": (d.data(forKey: "saved.postIDs.v1") ?? Data()).base64EncodedString()]
            _ = try? await request("/v1/me/state", method: "PUT", body: body)
        }
    }

    func experiences(_ id: String) async throws -> [SharedExperience] {
        try await json(ExperiencesResponse.self, "/v1/posts/\(id)/experiences").experiences
    }

    @discardableResult
    func addExperience(_ id: String, message: String, rating: Int?, location: CulturalPlace?, photo: Data?) async throws -> SharedExperience {
        var body: [String: Any] = ["message": message]
        if let rating { body["rating"] = rating }
        if let location {
            body["location"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(location))
        }
        if let photo { body["photo"] = photo.base64EncodedString() }
        return try await json(ExperienceResponse.self, "/v1/posts/\(id)/experiences", method: "POST", body: body).experience
    }

    func personalExperiences() async throws -> [SharedExperience] {
        var entries: [SharedExperience] = []
        var offset = 0
        while true {
            let data = try await request("/v1/me/experiences", query: [URLQueryItem(name: "offset", value: String(offset))])
            let page = try JSONDecoder().decode(PersonalExperiencesPage.self, from: data)
            entries.append(contentsOf: page.experiences)
            guard let next = page.next_offset, next > offset else { return entries }
            offset = next
        }
    }

    func proposeOrigin(_ id: String, location: CulturalPlace, message: String) async throws {
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(location))
        _ = try await request("/v1/posts/\(id)/origins", method: "POST",
                              body: ["location": encoded, "message": message])
    }

    func experienceImage(_ id: String) async throws -> Data {
        try await request("/v1/experiences/\(id)/image")
    }

    func experienceQueue() async throws -> [SharedExperience] {
        try await json(ExperiencesResponse.self, "/v1/moderation/experiences").experiences
    }

    func moderateExperience(_ id: String, approve: Bool) async throws {
        _ = try await request("/v1/moderation/experiences/\(id)/decision", method: "POST",
                              body: ["decision": approve ? "approve" : "reject"])
        await refresh()
    }

    func similarPosts(kind: ContributionKind, title: String, region: String, municipality: String) async throws -> [DuplicateMatch] {
        let data = try await request("/v1/posts/similar", query: [
            URLQueryItem(name: "kind", value: kind.rawValue),
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "municipality", value: municipality)
        ])
        return try JSONDecoder().decode(DuplicateResponse.self, from: data).matches
    }

    func discoveryPage(query: String, destination: Bool, cursor: String? = nil) async throws -> CommunityDiscoveryPage {
        var items = [URLQueryItem(name: "q", value: query),
                     URLQueryItem(name: "mode", value: destination ? "destination" : "element")]
        if let cursor { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        let data = try await request("/v1/discovery/search", query: items)
        let page = try JSONDecoder().decode(DiscoveryPage.self, from: data)
        return CommunityDiscoveryPage(posts: page.posts.map { FeedPost(remote: $0, image: images[$0.id]) },
                                      nextCursor: page.next_cursor)
    }

    func discoveryPhoto(_ id: String) async -> Data? {
        if let image = images[id] { return image }
        guard let data = try? await request("/v1/posts/\(id)/image") else { return nil }
        if images.count < 400 { images[id] = data }
        return data
    }

    func existingPost(_ id: String) async throws -> FeedPost {
        if let post = posts.first(where: { $0.id == id }) { return post }
        let response = try await json(PostResponse.self, "/v1/posts/\(id)")
        let image = try? await request("/v1/posts/\(id)/image")
        return FeedPost(remote: response.post, image: image)
    }

    func publish(_ contribution: CommunityContribution) async throws {
        guard user != nil, let photo = contribution.photoData else { throw failure("Inicia sesión y añade una foto.") }
        var locations: [CulturalPlace] = contribution.additionalLocations
        if let lat = contribution.latitude, let lon = contribution.longitude {
            locations.insert(CulturalPlace(id: UUID().uuidString, municipality: contribution.municipality ?? "",
                                           region: contribution.region, latitude: lat, longitude: lon), at: 0)
        }
        let encoded = try JSONEncoder().encode(locations)
        let locationJSON = try JSONSerialization.jsonObject(with: encoded)
        let body: [String: Any] = ["kind": contribution.kind.rawValue, "title": contribution.title,
            "region": contribution.region, "municipality": contribution.municipality ?? "",
            "details": contribution.details, "preparation": contribution.preparation ?? "",
            "tags": contribution.tags, "locations": locationJSON, "nationwide": contribution.isNationwide,
            "macroregions": (contribution.macroregionsRawValue ?? "").split(separator: "|").map(String.init),
            "photo": photo.base64EncodedString(), "source_reference": contribution.sourceReference ?? "",
            "community_attribution": contribution.communityAttribution ?? "",
            "cultural_review": contribution.culturalReviewFlag ?? false,
            "rights_confirmed": contribution.rightsConfirmed ?? false,
            "experience_confirmed": contribution.experienceConfirmed ?? false]
        let response = try await json(PostResponse.self, "/v1/posts", method: "POST", body: body)
        images[response.post.id] = photo
        posts.removeAll { $0.id == response.post.id }
        posts.insert(FeedPost(remote: response.post, image: photo), at: 0)
        await refresh()
    }

    func culturalLevelActivity() async throws -> CulturalLevelResponse {
        try await json(CulturalLevelResponse.self, "/v1/me/level")
    }

    func confirmExperience(_ id: String) async throws {
        _ = try await request("/v1/posts/\(id)/confirm-experience", method: "POST")
        await refresh()
    }

    func people(_ query: String) async throws -> [RemotePerson] {
        let data = try await request("/v1/users", query: [URLQueryItem(name: "q", value: query)])
        return try JSONDecoder().decode(PeopleResponse.self, from: data).users
    }

    func blockedPeople() async throws -> [RemotePerson] {
        try await json(PeopleResponse.self, "/v1/blocked").users
    }

    func unblock(_ id: String) async throws {
        _ = try await request("/v1/users/\(id)/block", method: "DELETE")
        await refresh()
    }

    func person(_ id: String) async throws -> RemotePerson {
        try await json(PersonResponse.self, "/v1/users/\(id)").person
    }

    func follow(_ id: String, enabled: Bool) async throws {
        guard user != nil else { throw failure("Inicia sesión para seguir perfiles.") }
        _ = try await request("/v1/users/\(id)/follow", method: enabled ? "PUT" : "DELETE")
    }

    func setLike(_ id: String) async throws {
        guard user != nil else { throw failure("Inicia sesión para dar Me gusta.") }
        let wasLiked = liked.contains(id)
        do {
            _ = try await request("/v1/posts/\(id)/like", method: wasLiked ? "DELETE" : "PUT")
        } catch {
            let apiError = error as NSError
            if apiError.domain == "MexicoCommunity", apiError.code == 404,
               CulturalEntry.examples.contains(where: { $0.id == id }) {
                throw failure("Este elemento del catálogo aún no está disponible en el servidor. Actualiza el servidor comunitario y vuelve a intentar.")
            }
            throw error
        }
        let engagement = try await json(EngagementResponse.self, "/v1/engagement")
        counts = engagement.counts
        liked = Set(engagement.liked)
    }

    func loadComments(_ id: String) async throws -> [CommunityComment] {
        let response = try await json(CommentResponse.self, "/v1/posts/\(id)/comments")
        return response.comments.map { CommunityComment(id: $0.id, author: $0.author, message: $0.message,
                                                        createdAt: Date(timeIntervalSince1970: Double($0.created))) }
    }

    func comment(_ id: String, message: String) async throws -> [CommunityComment] {
        guard user != nil else { throw failure("Inicia sesión para comentar.") }
        _ = try await request("/v1/posts/\(id)/comments", method: "POST", body: ["message": message])
        return try await loadComments(id)
    }

    func reportComment(_ id: String, reason: String) async throws {
        guard user != nil else { throw failure("Inicia sesión para denunciar.") }
        _ = try await request("/v1/comments/\(id)/report", method: "POST", body: ["reason": reason])
    }

    func deletePost(_ id: String) async throws {
        _ = try await request("/v1/posts/\(id)", method: "DELETE")
        await refresh()
    }

    func report(_ id: String, reason: String) async throws {
        guard user != nil else { throw failure("Inicia sesión para denunciar.") }
        _ = try await request("/v1/posts/\(id)/report", method: "POST", body: ["reason": reason])
    }

    func block(_ id: String) async throws {
        guard user != nil else { throw failure("Inicia sesión para bloquear.") }
        _ = try await request("/v1/users/\(id)/block", method: "PUT")
        await refresh()
    }

    func changePassword(current: String, password: String) async throws {
        _ = try await request("/v1/me/password", method: "POST", body: ["current": current, "password": password])
    }

    func requestReset(email: String) async throws {
        _ = try await request("/v1/auth/reset-request", method: "POST", body: ["email": email])
    }

    func resetPassword(code: String, password: String) async throws {
        _ = try await request("/v1/auth/reset-confirm", method: "POST", body: ["token": code, "password": password])
    }

    func signOut(delete: Bool = false) async throws {
        if delete {
            _ = try await request("/v1/me", method: "DELETE")
        } else {
            _ = try? await request("/v1/auth/logout", method: "POST")
        }
        clearSession(archive: !delete)
        await refresh()
    }

    private let localStateKeys = ["userProfile.culturalJournal.v1", "saved.postIDs.v1",
                                  "userProfile.avatar", "community.comments.v1"]

    private func expireSession() {
        stateTask?.cancel()
        token = nil
        user = nil
        SessionKeychain.write(nil)
        sessionState = .signedOut
        posts = []; sharedLocations = []; counts = [:]; ratingSummaries = [:]; liked = []; images = [:]; avatarCache = [:]
        Task { await refresh() }
    }

    private func prepareLocalState(for id: String) {
        let defaults = UserDefaults.standard
        let previousID = defaults.string(forKey: "userProfile.id") ?? ""
        guard previousID != id else { return }
        defaults.removeObject(forKey: "userProfile.avatarDirty")
        defaults.removeObject(forKey: "userProfile.avatarPreset")
        if !previousID.isEmpty { parkLocalState(for: previousID) }
        if !previousID.isEmpty || defaults.data(forKey: accountCacheKey(id)) != nil {
            clearLocalState()
        }
        restoreLocalState(for: id)
    }

    private func accountCacheKey(_ id: String) -> String { "community.accountCache." + id }

    private func parkLocalState(for id: String) {
        let defaults = UserDefaults.standard
        var data: [String: Data] = [:]
        for key in localStateKeys { data[key] = defaults.data(forKey: key) }
        if let encoded = try? JSONEncoder().encode(data) {
            defaults.set(encoded, forKey: accountCacheKey(id))
        }
    }

    private func restoreLocalState(for id: String) {
        let defaults = UserDefaults.standard
        guard let encoded = defaults.data(forKey: accountCacheKey(id)),
              let data = try? JSONDecoder().decode([String: Data].self, from: encoded) else { return }
        for key in localStateKeys { defaults.removeObject(forKey: key) }
        for (key, value) in data where localStateKeys.contains(key) { defaults.set(value, forKey: key) }
    }

    private func clearLocalState() {
        for key in localStateKeys { UserDefaults.standard.removeObject(forKey: key) }
    }

    private func clearSession(archive: Bool = true) {
        let previousID = UserDefaults.standard.string(forKey: "userProfile.id") ?? ""
        if !previousID.isEmpty {
            if archive { parkLocalState(for: previousID) }
            else { UserDefaults.standard.removeObject(forKey: accountCacheKey(previousID)) }
        }
        stateTask?.cancel()
        token = nil
        user = nil
        sessionState = .signedOut
        SessionKeychain.write(nil)
        let d = UserDefaults.standard
        for key in ["name", "id", "handle", "bio", "city", "website", "email"] { d.removeObject(forKey: "userProfile." + key) }
        d.removeObject(forKey: "userProfile.avatar")
        d.removeObject(forKey: "userProfile.avatarDirty")
        d.removeObject(forKey: "userProfile.avatarPreset")
        d.removeObject(forKey: "userProfile.culturalJournal.v1")
        d.removeObject(forKey: "saved.postIDs.v1")
        d.removeObject(forKey: "community.comments.v1")
        posts = []; counts = [:]; ratingSummaries = [:]; liked = []; images = [:]
    }
}

struct RemoteAccountView: View {
    private enum Field: Hashable { case name, handle, email, password, endpoint }

    @ObservedObject private var service = RemoteCommunity.shared
    @FocusState private var focusedField: Field?
    @State private var endpoint = ""
    @State private var email = ""
    @State private var password = ""
    @State private var manualPasswordFocused = false
    @State private var name = ""
    @State private var handle = ""
    @State private var registering = false
    @State private var busy = false
    @State private var message = ""
    @State private var validationMessage = ""
    @State private var connectionStatus = "Comprobando conexión…"
    @State private var connectionAvailable = false
    @State private var checkingConnection = false
    @State private var confirmingDelete = false
    #if DEBUG && targetEnvironment(simulator)
    @State private var showingPassword = true
    #else
    @State private var showingPassword = false
    #endif
    var onAuthenticated: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let user = service.user {
                    accountDetails(user)
                } else {
                    accessForm
                }

                connectionPanel

                VStack(alignment: .leading, spacing: 12) {
                    Text("Información").font(.headline)
                    CommunityLegalLinks()
                }
                .font(.subheadline)
            }
            .foregroundStyle(AppColors.tinta)
            .frame(maxWidth: 520, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { PremiumPageBackground() }
        .navigationTitle("Cuenta comunitaria")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Listo") { focusedField = nil; manualPasswordFocused = false }
            }
        }
        .onAppear { endpoint = service.baseURL?.absoluteString ?? "" }
        .task { await checkConnection() }
        .alert("Cuenta comunitaria", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
            Button("Aceptar", role: .cancel) { message = "" }
        } message: { Text(message) }
        .confirmationDialog("¿Eliminar definitivamente tu cuenta y contenido?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Eliminar cuenta", role: .destructive) { performSignOut(delete: true) }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var accessForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(registering ? "Crea tu cuenta" : "Inicia sesión")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Comparte tus historias y guarda tus descubrimientos.")
                .font(.subheadline).foregroundStyle(.secondary)

            Picker("Acceso", selection: $registering) {
                Text("Entrar").tag(false)
                Text("Crear cuenta").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: registering) { _, _ in
                focusedField = nil
                manualPasswordFocused = false
                validationMessage = ""
                #if DEBUG && targetEnvironment(simulator)
                showingPassword = true
                #else
                showingPassword = false
                #endif
            }

            if registering {
                field("Nombre", id: .name) {
                    TextField("Tu nombre", text: $name)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .focused($focusedField, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .handle }
                }
                field("Seudónimo", id: .handle) {
                    TextField("Por ejemplo, maria.mx", text: $handle)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focusedField, equals: .handle)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .email }
                }
            }

            field("Correo electrónico", id: .email) {
                TextField("tu@correo.com", text: $email)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit {
                        if showingPassword { manualPasswordFocused = true }
                        else { focusedField = .password }
                    }
            }

            field("Contraseña", id: .password) {
                HStack {
                    if showingPassword {
                        ManualPasswordInput(text: $password, isFocused: $manualPasswordFocused,
                                            onFocus: { focusedField = nil }, onSubmit: { authenticate() })
                            .frame(height: 44)
                            .overlay(alignment: .leading) {
                                if password.isEmpty {
                                    Text("Escribe aquí").foregroundStyle(.tertiary).allowsHitTesting(false)
                                }
                            }
                    } else {
                        SecureField("Escribe tu contraseña", text: $password)
                            .textContentType(passwordContentType)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focusedField, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { authenticate() }
                    }

                    Button {
                        setPasswordEntry(visible: !showingPassword)
                    } label: {
                        Image(systemName: showingPassword ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showingPassword ? "Ocultar contraseña" : "Mostrar contraseña")
                }
            }

            if showingPassword {
                Label("La contraseña se ve mientras escribes. Ocúltala con el ojo cuando termines.",
                      systemImage: "eye")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Button {
                    setPasswordEntry(visible: true)
                } label: {
                    Label("Escribir sin Autorrelleno", systemImage: "keyboard")
                        .font(.subheadline.weight(.semibold))
                }
            }

            Text("Usa al menos 8 caracteres.")
                .font(.footnote).foregroundStyle(.secondary)

            if !validationMessage.isEmpty {
                Label(validationMessage, systemImage: "exclamationmark.circle")
                    .font(.footnote.weight(.medium)).foregroundStyle(.red)
                    .accessibilityLabel(validationMessage)
            }

            Button { authenticate() } label: {
                HStack(spacing: 10) {
                    if busy { ProgressView().tint(.white) }
                    Text(busy ? "Conectando…" : (registering ? "Crear cuenta" : "Entrar"))
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 52)
                .background(AppColors.verdeFondo, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(busy)

            if !registering {
                NavigationLink("Recuperar contraseña") { CommunityPasswordView(mode: .reset) }
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func setPasswordEntry(visible: Bool) {
        focusedField = nil
        manualPasswordFocused = false
        showingPassword = visible
        if visible { manualPasswordFocused = true }
        else { focusedField = .password }
    }

    private var passwordContentType: UITextContentType? {
        #if DEBUG && targetEnvironment(simulator)
        // Avoid the simulator's password AutoFill popover while typing manually.
        return nil
        #else
        return registering ? .newPassword : .password
        #endif
    }

    private func field<Content: View>(_ title: String, id: Field, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
                .textFieldStyle(.plain)
                .foregroundStyle(AppColors.tinta)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(focusedField == id ? AppColors.verde : AppColors.linea, lineWidth: focusedField == id ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
    }

    private func accountDetails(_ user: RemoteUser) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(user.name).font(.title.bold())
            Text(user.email).foregroundStyle(.secondary)
            NavigationLink("Cambiar contraseña") { CommunityPasswordView(mode: .change) }
            Button("Cerrar sesión", role: .destructive) { performSignOut(delete: false) }
            Button("Eliminar cuenta y publicaciones", role: .destructive) { confirmingDelete = true }
        }
    }

    private var connectionPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if checkingConnection { ProgressView() }
                else {
                    Image(systemName: connectionAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(connectionAvailable ? .green : .orange)
                }
                Text(connectionStatus).font(.footnote)
            }
            if !connectionAvailable {
                Button("Reintentar conexión") { Task { await checkConnection() } }
                    .disabled(checkingConnection || busy)
                #if DEBUG && targetEnvironment(simulator)
                Text("En el Mac, inicia el servicio con bash scripts/start-community-dev.sh.")
                    .font(.footnote).foregroundStyle(.secondary)
                #endif
            }
            #if DEBUG
            DisclosureGroup("Configurar servidor") {
                field("Dirección del servidor", id: .endpoint) {
                    TextField("https://tu-servidor", text: $endpoint)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .focused($focusedField, equals: .endpoint)
                }
                Button("Guardar y conectar") {
                    Task {
                        do {
                            try service.setURL(endpoint)
                            focusedField = nil
                            await checkConnection()
                            if connectionAvailable { await service.start() }
                        } catch { message = error.localizedDescription }
                    }
                }
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @MainActor
    private func checkConnection() async {
        checkingConnection = true
        defer { checkingConnection = false }
        do {
            try await service.checkConnection()
            connectionAvailable = true
            connectionStatus = "Servidor comunitario conectado."
        } catch {
            connectionAvailable = false
            connectionStatus = error.localizedDescription
        }
    }

    private func validate() -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if registering && cleanName.isEmpty {
            validationMessage = "Introduce tu nombre."
            focusedField = .name
        } else if registering && cleanHandle.range(of: #"^[A-Za-z0-9._]{3,30}$"#, options: .regularExpression) == nil {
            validationMessage = "El seudónimo debe tener entre 3 y 30 letras, números, puntos o guiones bajos."
            focusedField = .handle
        } else if cleanEmail.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) == nil {
            validationMessage = "Introduce un correo electrónico válido."
            focusedField = .email
        } else if password.count < 8 {
            validationMessage = "La contraseña debe tener al menos 8 caracteres."
            if showingPassword { manualPasswordFocused = true }
            else { focusedField = .password }
        } else {
            validationMessage = ""
            focusedField = nil
            manualPasswordFocused = false
            return true
        }
        return false
    }

    private func authenticate() {
        guard !busy, validate() else { return }
        busy = true
        Task {
            defer { busy = false }
            await checkConnection()
            guard connectionAvailable else { message = connectionStatus; return }
            do {
                try await service.authenticate(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: password,
                    name: registering ? name.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                    handle: registering ? handle.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                )
                password = ""
                if let onAuthenticated { onAuthenticated() }
                else { message = registering ? "Cuenta creada correctamente." : "Sesión iniciada." }
            } catch { message = error.localizedDescription }
        }
    }

    private func performSignOut(delete: Bool) {
        Task {
            do { try await service.signOut(delete: delete) }
            catch { message = error.localizedDescription }
        }
    }
}

// A plain text view keeps manual entry independent of credential AutoFill.
private struct ManualPasswordInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var onFocus: () -> Void
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.textContentType = nil
        view.autocorrectionType = .no
        view.spellCheckingType = .no
        view.autocapitalizationType = .none
        view.keyboardType = .default
        view.returnKeyType = .go
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.textContainerInset = UIEdgeInsets(top: 10, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.accessibilityLabel = "Contraseña, entrada manual visible"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        let shouldFocus = isFocused
        if shouldFocus != view.isFirstResponder {
            DispatchQueue.main.async {
                guard context.coordinator.parent.isFocused == shouldFocus else { return }
                if shouldFocus { view.becomeFirstResponder() }
                else { view.resignFirstResponder() }
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ManualPasswordInput
        init(_ parent: ManualPasswordInput) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text ?? "" }
        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.onFocus()
            if !parent.isFocused { parent.isFocused = true }
        }
        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.isFocused { parent.isFocused = false }
        }
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange,
                      replacementText text: String) -> Bool {
            if text.contains("\n") || text.contains("\r") {
                parent.onSubmit()
                return false
            }
            return true
        }
    }
}

struct RemotePeopleView: View {
    @ObservedObject private var service = RemoteCommunity.shared
    @State private var people: [RemotePerson] = []
    @State private var query = ""
    @State private var message = ""

    var body: some View {
        List {
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            ForEach(filtered) { person in
                NavigationLink {
                    RemotePersonView(id: person.id)
                } label: {
                    HStack(spacing: 12) {
                        RemoteAvatarView(id: person.id, preset: person.avatar_preset, version: person.avatar_version, name: person.name)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(person.name).font(.headline)
                            Text("@" + person.handle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Personas")
        .searchable(text: $query, prompt: "Nombre o seudónimo")
        .task(id: query) {
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
                let results = try await service.people(query)
                if !Task.isCancelled { people = results; message = "" }
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    private var filtered: [RemotePerson] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return people.filter { needle.isEmpty || ($0.name + " " + $0.handle).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(needle) }
    }
}

struct RemotePersonView: View {
    @ObservedObject private var service = RemoteCommunity.shared
    let id: String
    @State private var person: RemotePerson?
    @State private var message = ""
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let person {
                    RemoteAvatarView(id: person.id, preset: person.avatar_preset, version: person.avatar_version, name: person.name, size: 88)
                    Text(person.name).font(.largeTitle.bold())
                    Text("@" + person.handle).foregroundStyle(.secondary)
                    if !person.bio.isEmpty { Text(person.bio) }
                    if !person.city.isEmpty { Label(person.city, systemImage: "mappin.and.ellipse") }
                    if service.user?.id != id {
                        Button(person.following ? "Siguiendo" : "Seguir") {
                            busy = true
                            Task {
                                defer { busy = false }
                                do {
                                    try await service.follow(id, enabled: !person.following)
                                    self.person = try await service.person(id)
                                } catch { message = error.localizedDescription }
                            }
                        }.buttonStyle(.borderedProminent).disabled(busy)
                    }
                    Text("Publicaciones").font(.title2.bold())
                    ForEach(service.posts.filter { $0.ownerID == id && $0.publicationStatus == "published" }) { post in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(post.title).font(.headline)
                            Text(post.details).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Perfil cultural").navigationBarTitleDisplayMode(.inline)
        .task {
            do { person = try await service.person(id) }
            catch { message = error.localizedDescription }
        }
    }
}

struct CommunityPasswordView: View {
    enum Mode { case change, reset }
    let mode: Mode
    @State private var current = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var email = ""
    @State private var code = ""
    @State private var message = ""
    @State private var busy = false

    var body: some View {
        Form {
            if mode == .reset {
                Section("Solicitar código") {
                    TextField("Correo electrónico", text: $email)
                        .keyboardType(.emailAddress).textContentType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Enviar código") {
                        run {
                            try await RemoteCommunity.shared.requestReset(email: email)
                            message = "Si existe una cuenta con ese correo, recibirás un código."
                        }
                    }.disabled(email.isEmpty || busy)
                }
            }
            Section(mode == .change ? "Cambiar contraseña" : "Restablecer contraseña") {
                if mode == .change {
                    SecureField("Contraseña actual", text: $current).textContentType(.password)
                } else {
                    TextField("Código del correo", text: $code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                SecureField("Nueva contraseña", text: $password).textContentType(.newPassword)
                SecureField("Confirmar contraseña", text: $confirmation).textContentType(.newPassword)
                Button("Guardar contraseña") {
                    run {
                        if mode == .change {
                            try await RemoteCommunity.shared.changePassword(current: current, password: password)
                        } else {
                            try await RemoteCommunity.shared.resetPassword(code: code, password: password)
                        }
                        current = ""; password = ""; confirmation = ""; code = ""
                        message = "Contraseña actualizada."
                    }
                }
                .disabled(busy || password.count < 8 || password != confirmation || (mode == .change ? current.isEmpty : code.isEmpty))
            }
            if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle(mode == .change ? "Contraseña" : "Recuperación")
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch { message = error.localizedDescription }
        }
    }
}

struct CommunityLegalLinks: View {
    private func configuredURL(_ key: String) -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
    private var supportURL: URL? {
        guard let email = Bundle.main.object(forInfoDictionaryKey: "CommunitySupportEmail") as? String,
              email.contains("@"), !email.contains("$") else { return nil }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = email
        return components.url
    }
    var body: some View {
        if let url = configuredURL("CommunityPrivacyURL") { Link("Privacidad", destination: url) }
        if let url = configuredURL("CommunityTermsURL") { Link("Condiciones de uso", destination: url) }
        if let url = supportURL { Link("Contactar soporte", destination: url) }
    }
}

struct BlockedPeopleView: View {
    @State private var people: [RemotePerson] = []
    @State private var message = ""
    var body: some View {
        List {
            if people.isEmpty { Text("No hay perfiles bloqueados.").foregroundStyle(.secondary) }
            ForEach(people) { person in
                HStack {
                    Text(person.name)
                    Spacer()
                    Button("Desbloquear") {
                        Task {
                            do {
                                try await RemoteCommunity.shared.unblock(person.id)
                                people = try await RemoteCommunity.shared.blockedPeople()
                            } catch { message = error.localizedDescription }
                        }
                    }
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
        .navigationTitle("Perfiles bloqueados")
        .task {
            do { people = try await RemoteCommunity.shared.blockedPeople() }
            catch { message = error.localizedDescription }
        }
    }
}
