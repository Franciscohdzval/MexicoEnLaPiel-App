import MapKit
import SwiftUI

struct CulturalMemory: Identifiable, Codable, Hashable {
    var id: String
    var postID: String
    var title: String
    var kindRawValue: String
    var location: String
    var locationID: String? = nil
    var recordedPlace: CulturalPlace? = nil
    var sharedExperienceID: String? = nil
    var rating: Int
    var note: String
    var loggedAt: Date

    var kind: ContributionKind { ContributionKind(rawValue: kindRawValue) ?? .recipe }
    var actionTitle: String { kind == .place ? "Lo visité" : "Lo probé" }

    var shareText: String {
        let stars = String(repeating: "★", count: max(1, min(rating, 5)))
        let comment = note.isEmpty ? "" : "\n\n\(note)"
        let place = location.isEmpty ? "" : " · \(location)"
        return "\(actionTitle): \(title)\(place)\nMi nota: \(stars) (\(rating)/5)\(comment)\n\nMis experiencias · México en la Piel"
    }
}

enum CulturalJournalStore {
    static func entries(from data: Data) -> [CulturalMemory] {
        (try? JSONDecoder().decode([CulturalMemory].self, from: data)) ?? []
    }

    static func encoded(_ entries: [CulturalMemory]) -> Data {
        (try? JSONEncoder().encode(entries)) ?? Data()
    }

    static func upserting(_ entry: CulturalMemory, into entries: [CulturalMemory]) -> [CulturalMemory] {
        var updated = entries.filter { $0.id != entry.id && ($0.postID != entry.postID || $0.locationID != entry.locationID) }
        updated.insert(entry, at: 0)
        return updated
    }
}

struct ExperienceRatingSheet: View {
    @Environment(\.dismiss) private var dismiss

    let post: FeedPost
    var locationOverride: String? = nil
    var locationID: String? = nil
    let existing: CulturalMemory?
    let onSave: (CulturalMemory) -> Void

    @State private var rating = 5
    @State private var note = ""
    @State private var selectedState = ""
    @State private var selectedLocationID = ""
    @State private var recordedPlace: CulturalPlace?
    @State private var choosingNewPlace = false
    @State private var shareWithCommunity = false
    @State private var saving = false
    @State private var sharingError: String?

    private var actionTitle: String { post.kind == .place ? "Lo visité" : "Lo probé" }
    private var chosenLocation: CulturalPlace? {
        post.mapLocations.first { $0.id == selectedLocationID }
    }

    private var effectiveLocation: String {
        if let recordedPlace { return recordedPlace.displayName }
        if post.hasBroadCoverage { return selectedState }
        return locationOverride ?? chosenLocation?.displayName ?? post.location
    }

    private var resolvedLocationID: String? {
        if let recordedPlace { return recordedPlace.id }
        if post.hasBroadCoverage {
            return selectedState.isEmpty ? nil : "state:\(selectedState)"
        }
        if let locationID { return locationID }
        return post.mapLocations.count > 1 ? selectedLocationID : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 23) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("REGISTRAR EXPERIENCIA")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.6)
                            .foregroundStyle(AppColors.oro)
                        Text(post.title)
                            .font(.system(size: 30, weight: .semibold, design: .serif))
                            .tracking(-0.7)
                            .foregroundStyle(AppColors.tinta)
                            .fixedSize(horizontal: false, vertical: true)
                        Label(effectiveLocation.isEmpty ? post.kind.title : effectiveLocation, systemImage: "mappin.and.ellipse")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.tinta.opacity(0.58))
                    }
                    .padding(.top, 14)

                    if !post.hasBroadCoverage && locationOverride == nil && post.mapLocations.count > 1 {
                        Picker("Ubicación conocida", selection: Binding(
                            get: { selectedLocationID },
                            set: { selectedLocationID = $0; recordedPlace = nil }
                        )) {
                            Text("Selecciona una ubicación").tag("")
                            ForEach(post.mapLocations) { place in
                                Text(place.displayName).tag(place.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .padding(15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 16))
                    }

                    if post.kind != .place {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("¿Dónde lo probaste?")
                                .font(.headline).foregroundStyle(AppColors.tinta)
                            Text("Elige el lugar donde lo probaste, aunque sea distinto de su origen.")
                                .font(.footnote).foregroundStyle(AppColors.tinta.opacity(0.58))
                            Button { choosingNewPlace = true } label: {
                                Label(recordedPlace?.displayName ?? "Añadir otra ubicación", systemImage: "mappin.and.ellipse")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if recordedPlace != nil {
                                Button("Quitar ubicación añadida", role: .destructive) {
                                    recordedPlace = nil
                                    if post.hasBroadCoverage { selectedState = "" }
                                }.font(.footnote)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18))
                    }

                    HStack(spacing: 13) {
                        CulturalKindSymbol(kind: post.kind, size: 18)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(post.kind.accentColor)
                            .frame(width: 48, height: 48)
                            .background(post.kind.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(actionTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppColors.tinta)
                            Text(existing == nil ? "Guárdalo en tus experiencias" : "Actualiza tu experiencia")
                                .font(.caption)
                                .foregroundStyle(AppColors.tinta.opacity(0.55))
                        }
                        Spacer()
                    }
                    .padding(15)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(alignment: .leading, spacing: 13) {
                        Text("¿Qué nota le das?")
                            .font(.headline)
                            .foregroundStyle(AppColors.tinta)
                        HStack(spacing: 10) {
                            ForEach(1...5, id: \.self) { value in
                                Button { rating = value } label: {
                                    Image(systemName: value <= rating ? "star.fill" : "star")
                                        .font(.system(size: 28, weight: .medium))
                                        .foregroundStyle(value <= rating ? AppColors.oro : AppColors.tinta.opacity(0.24))
                                        .frame(maxWidth: .infinity)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(value) de 5 estrellas")
                            }
                        }
                        Text(ratingCaption)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppColors.tinta.opacity(0.58))
                    }
                    .padding(18)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Una nota para recordarlo")
                            .font(.headline)
                            .foregroundStyle(AppColors.tinta)
                        TextField("¿Qué fue lo que más te gustó?", text: $note, axis: .vertical)
                            .lineLimit(4...7)
                            .padding(15)
                            .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    Toggle("Compartir valoración con la comunidad", isOn: $shareWithCommunity)
                        .font(.subheadline.weight(.semibold))
                        .tint(AppColors.verde)
                        .padding(16)
                        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18))
                    Label(shareWithCommunity ? "Tu valoración y nota se enviarán a revisión para que otras personas puedan verlas." : "Tu nota se guarda en tus descubrimientos privados.", systemImage: "square.and.arrow.up")
                        .font(.footnote)
                        .foregroundStyle(AppColors.tinta.opacity(0.58))
                        .padding(.horizontal, 3)
                        .padding(.bottom, 20)
                    if let sharingError { Text(sharingError).font(.footnote).foregroundStyle(.red) }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .navigationTitle(actionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(shareWithCommunity ? "Guardar y enviar" : "Guardar") {
                        Task { await save() }
                    }
                        .fontWeight(.semibold)
                        .disabled(saving || (post.hasBroadCoverage && selectedState.isEmpty))
                }
            }
            .onAppear {
                rating = existing?.rating ?? 5
                note = existing?.note ?? ""
                selectedLocationID = locationID ?? existing?.locationID ?? ""
                selectedState = MexicanStates.state(in: locationOverride ?? existing?.location ?? "") ?? ""
                recordedPlace = existing?.recordedPlace
            }
            .sheet(isPresented: $choosingNewPlace) {
                AdditionalLocationEditor { place in
                    recordedPlace = place
                    if post.hasBroadCoverage { selectedState = place.region }
                }
            }
        }
        .tint(AppColors.verde)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var ratingCaption: String {
        switch rating {
        case 1: return "No fue para mí"
        case 2: return "Podría mejorar"
        case 3: return "Me gustó"
        case 4: return "Muy bueno"
        default: return "Una experiencia inolvidable"
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        var submittedID: String?
        if shareWithCommunity {
            let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if let issue = ContributionModeration.textIssue(in: [text]) { sharingError = issue; return }
            let message = post.hasBroadCoverage ? ["Estado: \(selectedState)", text].filter { !$0.isEmpty }.joined(separator: " · ") : text
            let publicLocation = recordedPlace ?? chosenLocation.flatMap { $0.isApproximateCoverage ? nil : $0 }
            do {
                let submitted = try await RemoteCommunity.shared.addExperience(post.id, message: message, rating: rating,
                                                                                location: post.kind == .place ? nil : publicLocation, photo: nil)
                submittedID = submitted.id
                NotificationCenter.default.post(name: .sharedExperienceSubmitted, object: nil)
            } catch { sharingError = error.localizedDescription; return }
        }
        let previousID = existing.flatMap { entry -> String? in
            if entry.locationID == resolvedLocationID { return entry.id }
            if entry.locationID == nil &&
                MexicanStates.normalized(entry.location) == MexicanStates.normalized(effectiveLocation) {
                return entry.id
            }
            return nil
        }
        let memory = CulturalMemory(
            id: previousID ?? UUID().uuidString,
            postID: post.id,
            title: post.title,
            kindRawValue: post.kind.rawValue,
            location: effectiveLocation,
            locationID: resolvedLocationID,
            recordedPlace: recordedPlace,
            sharedExperienceID: submittedID ?? (
                previousID != nil && existing?.rating == rating &&
                existing?.note.trimmingCharacters(in: .whitespacesAndNewlines) == note.trimmingCharacters(in: .whitespacesAndNewlines)
                ? existing?.sharedExperienceID : nil
            ),
            rating: rating,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            loggedAt: .now
        )
        onSave(memory)
        dismiss()
    }
}

struct CulturalDiaryView: View {
    let posts: [FeedPost]

    @ObservedObject private var community = RemoteCommunity.shared
    @AppStorage("userProfile.culturalJournal.v1") private var journalData = Data()
    @State private var selectedFilter: DiaryFilter = .all
    @State private var presentation: DiscoveryPresentation = .list
    @State private var visibility: DiscoveryVisibility = .all
    @State private var sharingEntry: CulturalMemory?
    @State private var shared: [SharedExperience] = []
    @State private var loadError: String?
    @State private var selectedMapID: String?
    @State private var showTimeline = false
    @State private var camera = MapCameraPosition.region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.63, longitude: -102.55),
        span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 32)))

    private var entries: [CulturalMemory] { CulturalJournalStore.entries(from: journalData) }
    private var records: [DiscoveryRecord] {
        var used = Set<String>()
        var result: [DiscoveryRecord] = entries.map { memory in
            let linked = shared.first { $0.id == memory.sharedExperienceID } ?? shared.first { item in
                guard memory.sharedExperienceID == nil, !used.contains(item.id),
                      item.post_id == memory.postID, item.rating == memory.rating,
                      abs(Date(timeIntervalSince1970: Double(item.created)).timeIntervalSince(memory.loggedAt)) < 300 else { return false }
                let note = memory.note.trimmingCharacters(in: .whitespacesAndNewlines)
                let sameLocation = item.location.map {
                    MexicanStates.normalized($0.displayName) == MexicanStates.normalized(memory.location)
                } ?? (memory.kind == .place || item.message.contains("Estado: " + memory.location))
                return sameLocation && (note.isEmpty || item.message.contains(note))
            }
            if let linked { used.insert(linked.id) }
            let post = posts.first { $0.id == memory.postID }
            let place = linked?.location ?? memory.recordedPlace ?? post?.mapLocations.first(where: {
                $0.id == memory.locationID || MexicanStates.normalized($0.displayName) == MexicanStates.normalized(memory.location)
            }) ?? stateReference(for: memory.location)
            return DiscoveryRecord(id: "memory:" + memory.id, title: memory.title, kind: memory.kind,
                                   location: place, locationName: place?.displayName ?? memory.location,
                                   rating: memory.rating, note: memory.note, date: memory.loggedAt,
                                   status: linked?.status ?? (memory.sharedExperienceID == nil ? "private" : "submitted"),
                                   memory: memory)
        }
        for item in shared where !used.contains(item.id) {
            let post = posts.first { $0.id == item.post_id }
            let place = item.location ?? (post?.kind == .place ? post?.mapLocations.first : nil)
            result.append(DiscoveryRecord(id: "shared:" + item.id, title: post?.title ?? item.post_id.replacingOccurrences(of: "-", with: " ").capitalized,
                                          kind: post?.kind ?? .recipe, location: place, locationName: place?.displayName ?? "",
                                          rating: item.rating, note: item.message,
                                          date: Date(timeIntervalSince1970: Double(item.created)),
                                          status: item.status, memory: nil))
        }
        return result.sorted { $0.date > $1.date }
    }

    private func stateReference(for value: String) -> CulturalPlace? {
        guard let state = MexicanStates.state(in: value),
              MexicanStates.normalized(value) == MexicanStates.normalized(state),
              let point = StateReferencePoints.coordinate(for: state) else { return nil }
        return CulturalPlace(id: "state:" + state, municipality: "Cobertura aproximada", region: state,
                             latitude: point.latitude, longitude: point.longitude)
    }

    private var visibleEntries: [DiscoveryRecord] {
        records.filter { entry in
            switch visibility {
            case .all: break
            case .privateOnly: if entry.status != "private" { return false }
            case .community: if entry.status == "private" { return false }
            }
            switch selectedFilter {
            case .all: return true
            case .places: return entry.kind == .place
            case .tasted: return entry.kind != .place
            }
        }
    }
    private var visitedCount: Int { records.filter { $0.kind == .place }.count }
    private var tastedCount: Int { records.filter { $0.kind != .place }.count }
    private var averageRating: Double? {
        let ratings = records.compactMap(\.rating)
        guard !ratings.isEmpty else { return nil }
        return Double(ratings.reduce(0, +)) / Double(ratings.count)
    }

    private func loadShared() async {
        guard let userID = community.user?.id else { shared = []; loadError = nil; return }
        do {
            let fetched = try await community.personalExperiences()
            guard community.user?.id == userID else { return }
            shared = fetched
            loadError = nil
        } catch {
            if community.user?.id == userID { loadError = "No se pudieron actualizar tus aportaciones de la comunidad." }
        }
    }

    private func fitMap() {
        let points = visibleEntries.compactMap { $0.location?.coordinate }
        guard let first = points.first else { return }
        let lats = points.map(\.latitude)
        let lons = points.map(\.longitude)
        let minLat = lats.min() ?? first.latitude, maxLat = lats.max() ?? first.latitude
        let minLon = lons.min() ?? first.longitude, maxLon = lons.max() ?? first.longitude
        camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                                                           longitude: (minLon + maxLon) / 2),
                                           span: MKCoordinateSpan(latitudeDelta: max(0.15, (maxLat - minLat) * 1.5),
                                                                  longitudeDelta: max(0.15, (maxLon - minLon) * 1.5))))
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 21) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(AppColors.oro)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MI RUTA POR MÉXICO")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(AppColors.oro)
                        Text("Lugares visitados, platillos y bebidas que probaste, con tus valoraciones.")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.tinta.opacity(0.62))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 12)

                HStack(spacing: 10) {
                    stat(value: "\(visitedCount)", title: "VISITADOS", symbol: "mappin.and.ellipse", color: AppColors.verde)
                    stat(value: "\(tastedCount)", title: "PROBADOS", symbol: "fork.knife", color: AppColors.chile)
                        stat(value: averageRating.map { String(format: "%.1f", $0) } ?? "—", title: "PROMEDIO", symbol: "star.fill", color: AppColors.oro)
                }

                Picker("Vista", selection: $presentation) {
                    Label("Lista", systemImage: "list.bullet").tag(DiscoveryPresentation.list)
                    Label("Mapa", systemImage: "map").tag(DiscoveryPresentation.map)
                }
                .pickerStyle(.segmented)

                if presentation == .map {
                    discoveryMap
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filter(.all, title: "Todo")
                        filter(.places, title: "Visitados")
                        filter(.tasted, title: "Probados")
                    }
                }
                Picker("Visibilidad", selection: $visibility) {
                    Text("Todo").tag(DiscoveryVisibility.all)
                    Text("Privados").tag(DiscoveryVisibility.privateOnly)
                    Text("Comunidad").tag(DiscoveryVisibility.community)
                }
                .pickerStyle(.segmented)

                if visibleEntries.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 11) {
                        ForEach(visibleEntries) { entry in
                            discoveryRow(entry)
                        }
                    }
                }

                if let loadError {
                    Text(loadError).font(.footnote).foregroundStyle(.secondary)
                    Button("Reintentar sincronización") { Task { await loadShared() } }
                }

                Text("Los descubrimientos privados se guardan en este dispositivo. Las aportaciones enviadas se sincronizan con tu cuenta.")
                    .font(.caption)
                    .foregroundStyle(AppColors.tinta.opacity(0.5))
                    .padding(.horizontal, 3)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background { PremiumPageBackground() }
        .navigationTitle("Mis descubrimientos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppColors.crema, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sheet(item: $sharingEntry) { memory in
            ExperienceShareSheet(entry: memory, post: posts.first { $0.id == memory.postID })
        }
        .task(id: community.user?.id) {
            shared = []
            await loadShared()
        }
        .refreshable { await loadShared() }
        .onReceive(NotificationCenter.default.publisher(for: .sharedExperienceSubmitted)) { _ in
            Task { await loadShared() }
        }
        .onChange(of: presentation) { _, value in if value == .map { fitMap() } }
        .onChange(of: visibleEntries.map(\.id)) { _, _ in
            selectedMapID = nil
            if presentation == .map { fitMap() }
        }
    }

    private var discoveryMap: some View {
        VStack(alignment: .leading, spacing: 10) {
            Map(position: $camera) {
                if showTimeline && timelinePoints.count > 1 {
                    MapPolyline(coordinates: timelinePoints)
                        .stroke(AppColors.verde, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [5, 6]))
                }
                ForEach(visibleEntries) { entry in
                    if let place = entry.location {
                        Annotation(entry.title, coordinate: place.coordinate, anchor: .bottom) {
                            Button { selectedMapID = entry.id } label: {
                                CulturalKindSymbol(kind: entry.kind, size: 18)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 36, height: 36)
                                    .background(entry.color, in: Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 2))
                            }
                            .accessibilityLabel("\(entry.title), \(entry.statusTitle)")
                        }
                    }
                }
            }
            .mapControls { MapCompass(); MapScaleView() }
            .frame(height: 340)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    legend("Privado", color: AppColors.chile)
                    legend("Publicado", color: AppColors.verde)
                    legend("En revisión", color: AppColors.oro)
                    legend("No aprobado", color: .gray)
                }
            }
            if timelinePoints.count > 1 {
                Toggle("Unir visitas en orden de fecha", isOn: $showTimeline)
                    .font(.subheadline)
                    .tint(AppColors.verde)
                if showTimeline {
                    Text("Las líneas unen puntos por fecha y no indican rutas de viaje.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let selectedMapID, let entry = visibleEntries.first(where: { $0.id == selectedMapID }) {
                discoveryRow(entry)
            }
            let missing = visibleEntries.filter { $0.location == nil }.count
            if missing > 0 {
                Text("\(missing) sin ubicación disponible. Puedes verlos en la lista.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var timelinePoints: [CLLocationCoordinate2D] {
        var points: [CLLocationCoordinate2D] = []
        for entry in visibleEntries.reversed() {
            guard let place = entry.location, !place.isApproximateCoverage else { continue }
            let point = place.coordinate
            if let last = points.last, last.latitude == point.latitude, last.longitude == point.longitude { continue }
            points.append(point)
        }
        return points
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 11) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 23, weight: .light))
                .foregroundStyle(AppColors.oro)
                .frame(width: 52, height: 52)
                .background(AppColors.oro.opacity(0.11), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            Text("Tu próxima historia empieza aquí.")
                .font(.system(size: 21, weight: .semibold, design: .serif))
                .foregroundStyle(AppColors.tinta)
            Text("En Inicio o en el mapa, toca “Registrar” en un lugar, platillo o bebida para guardarlo con tu nota.")
                .font(.subheadline)
                .lineSpacing(3)
                .foregroundStyle(AppColors.tinta.opacity(0.62))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(19)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppColors.linea.opacity(0.5), lineWidth: 1))
    }

    private func stat(value: String, title: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(AppColors.tinta)
            Text(title)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(AppColors.tinta.opacity(0.52))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(AppColors.linea.opacity(0.45), lineWidth: 1))
    }

    private func filter(_ filter: DiaryFilter, title: String) -> some View {
        let selected = selectedFilter == filter
        return Button { selectedFilter = filter } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? AppColors.crema : AppColors.tinta.opacity(0.68))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? AppColors.verde : AppColors.superficie, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func discoveryRow(_ entry: DiscoveryRecord) -> some View {
        HStack(spacing: 12) {
            CulturalKindSymbol(kind: entry.kind, size: 18)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(entry.kind.accentColor)
                .frame(width: 44, height: 44)
                .background(entry.kind.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.tinta)
                    .lineLimit(1)
                Text(entry.locationName.isEmpty ? "Sin ubicación" : entry.locationName)
                    .font(.caption2)
                    .foregroundStyle(AppColors.tinta.opacity(0.55))
                    .lineLimit(1)
                HStack(spacing: 2) {
                    if let rating = entry.rating {
                    ForEach(1...5, id: \.self) { star in
                        Image(systemName: star <= rating ? "star.fill" : "star")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(star <= rating ? AppColors.oro : AppColors.tinta.opacity(0.2))
                    }
                    }
                    Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(AppColors.tinta.opacity(0.48))
                        .padding(.leading, 3)
                }
                Label(entry.statusTitle, systemImage: entry.status == "private" ? "lock.fill" : "person.2.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(entry.color)
                if !entry.note.isEmpty {
                    Text(entry.note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            if let memory = entry.memory {
            Button { sharingEntry = memory } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColors.verde)
                    .frame(width: 36, height: 36)
                    .background(AppColors.verde.opacity(0.1), in: Circle())
            }
            .accessibilityLabel("Compartir reseña de \(entry.title)")
            }
        }
        .padding(11)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppColors.linea.opacity(0.42), lineWidth: 1))
    }
}

private enum DiscoveryPresentation { case list, map }
private enum DiscoveryVisibility { case all, privateOnly, community }

private struct DiscoveryRecord: Identifiable {
    let id: String
    let title: String
    let kind: ContributionKind
    let location: CulturalPlace?
    let locationName: String
    let rating: Int?
    let note: String
    let date: Date
    let status: String
    let memory: CulturalMemory?

    var statusTitle: String {
        switch status {
        case "private": return "Privado"
        case "published": return "Publicado en la comunidad"
        case "pending": return "En revisión"
        case "rejected": return "No aprobado"
        default: return "Enviado a la comunidad"
        }
    }

    var color: Color {
        switch status {
        case "private": return AppColors.chile
        case "published": return AppColors.verde
        case "rejected": return .gray
        default: return AppColors.oro
        }
    }
}

private enum DiaryFilter {
    case all
    case places
    case tasted
}


enum MexicanStates {
    static let names = [
        "Aguascalientes", "Baja California", "Baja California Sur", "Campeche",
        "Chiapas", "Chihuahua", "Ciudad de México", "Coahuila", "Colima",
        "Durango", "Estado de México", "Guanajuato", "Guerrero", "Hidalgo",
        "Jalisco", "Michoacán", "Morelos", "Nayarit", "Nuevo León", "Oaxaca",
        "Puebla", "Querétaro", "Quintana Roo", "San Luis Potosí", "Sinaloa",
        "Sonora", "Tabasco", "Tamaulipas", "Tlaxcala", "Veracruz", "Yucatán", "Zacatecas"
    ]

    static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_MX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func state(in value: String) -> String? {
        let parts = value.components(separatedBy: CharacterSet(charactersIn: ",·|"))
            .map(normalized)
        let aliases = ["cdmx": "Ciudad de México", "df": "Ciudad de México",
                       "edomex": "Estado de México", "coahuila de zaragoza": "Coahuila",
                       "michoacan de ocampo": "Michoacán", "veracruz de ignacio de la llave": "Veracruz"]
        for part in parts.reversed() {
            if let alias = aliases[part] { return alias }
            if let name = names.first(where: { normalized($0) == part }) { return name }
        }
        return nil
    }
}

struct DiscoveryProgress {
    let posts: [FeedPost]
    let memories: [CulturalMemory]
    let state: String?

    private var uniquePosts: [FeedPost] {
        var seen = Set<String>()
        return posts.filter { seen.insert($0.id).inserted }
    }

    func available(_ kind: ContributionKind) -> [FeedPost] {
        uniquePosts.filter { post in
            guard post.kind == kind else { return false }
            guard let state else { return true }
            return post.coverageStates.contains(state) || post.mapLocations.contains { MexicanStates.state(in: $0.region) == state }
                || MexicanStates.state(in: post.region) == state
        }
    }

    func memory(for post: FeedPost) -> CulturalMemory? {
        memories.first { memory in
            guard memory.postID == post.id else { return false }
            guard let state else { return true }
            if post.hasBroadCoverage { return MexicanStates.state(in: memory.location) == state }
            if let id = memory.locationID, let place = post.mapLocations.first(where: { $0.id == id }) {
                return MexicanStates.state(in: place.region) == state
            }
            if let recordedState = MexicanStates.state(in: memory.location) {
                return recordedState == state
            }
            return !post.hasBroadCoverage && memory.locationID == nil && MexicanStates.state(in: post.region) == state
        }
    }

    func discovered(_ kind: ContributionKind) -> Int {
        available(kind).filter { memory(for: $0) != nil }.count
    }

    func fraction(_ kind: ContributionKind) -> Double {
        let count = available(kind).count
        return count == 0 ? 0 : Double(discovered(kind)) / Double(count)
    }

    var total: Int { ContributionKind.allCases.reduce(0) { $0 + available($1).count } }
    var completed: Int { ContributionKind.allCases.reduce(0) { $0 + discovered($1) } }
    var fraction: Double { total == 0 ? 0 : Double(completed) / Double(total) }

    func location(for post: FeedPost) -> CulturalPlace? {
        guard !post.hasBroadCoverage else { return nil }
        if let state {
            return post.mapLocations.first { MexicanStates.state(in: $0.region) == state }
        }
        return post.mapLocations.first
    }
}
