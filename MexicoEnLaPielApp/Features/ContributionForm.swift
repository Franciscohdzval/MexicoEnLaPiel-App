import MapKit
import PhotosUI
import SwiftUI
import UIKit

private enum ContributionLocationScope: String, CaseIterable, Identifiable {
    case single
    case multiple
    case regional
    case nationwide

    var id: String { rawValue }
    var title: String {
        switch self {
        case .single: return "Un sitio"
        case .multiple: return "Varios"
        case .regional: return "Regiones"
        case .nationwide: return "Todo México"
        }
    }
}

struct ContributionForm: View {
    @Environment(\.dismiss) private var dismiss

    @State private var kind: ContributionKind = .recipe
    @State private var title = ""
    @State private var selectedTags: Set<String> = []
    @State private var region = ""
    @State private var municipality = ""
    @State private var details = ""
    @State private var preparation = ""
    @State private var sourceReference = ""
    @State private var communityAttribution = ""
    @State private var culturalReviewFlag = false
    @State private var rightsConfirmed = false
    @State private var experienceConfirmed = false
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var locationScope: ContributionLocationScope = .single
    @State private var selectedRegions: Set<MexicoMacroregion> = []
    @State private var additionalLocations: [CulturalPlace] = []
    @State private var showingMapPicker = false
    @State private var showingAdditionalLocationEditor = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var isConvertingPhoto = false
    @State private var photoError: String?
    @State private var placeSearchQuery = ""
    @State private var placeSearchResults: [MKMapItem] = []
    @State private var isSearchingPlaces = false
    @State private var isCheckingModeration = false
    @State private var showingModerationAlert = false
    @State private var moderationMessage = ""
    @State private var duplicateMatches: [DuplicateMatch] = []
    @State private var duplicateCheckedKey = ""
    @State private var duplicateError: String?
    @State private var duplicateRetry = 0
    @State private var originTarget: DuplicateMatch?
    @FocusState private var placeSearchFocused: Bool
    private enum OriginField: Hashable { case state, municipality }
    @FocusState private var originFocus: OriginField?
    @State private var municipalitySuggestions: [MKMapItem] = []
    @State private var searchingMunicipalities = false

    let defaultAuthorName: String
    let defaultOwnerID: String
    let onSave: (CommunityContribution) async throws -> Void
    let onOpenExisting: (String) -> Void

    private var duplicateSearchKey: String {
        [kind.rawValue, title.trimmingCharacters(in: .whitespacesAndNewlines), region, municipality].joined(separator: "|")
    }

    private func lookupKey(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
            .lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var bundledDuplicates: [DuplicateMatch] {
        let query = lookupKey(title)
        guard query.count >= 3 else { return [] }
        return CulturalEntry.examples.compactMap { entry in
            guard entry.kind == kind else { return nil }
            let name = lookupKey(entry.title)
            guard name == query || name.split(separator: " ").contains(where: { $0.hasPrefix(query) }) else { return nil }
            let sameLocation = kind != .place || (!region.isEmpty && !municipality.isEmpty &&
                lookupKey(region) == lookupKey(entry.region) && lookupKey(municipality) == lookupKey(entry.municipality))
            return DuplicateMatch(id: entry.id, kind: entry.kind.rawValue, title: entry.title,
                                  region: entry.region, municipality: entry.municipality,
                                  status: "published", exact: name == query && sameLocation)
        }
    }

    private var visibleDuplicates: [DuplicateMatch] {
        let remote = duplicateCheckedKey == duplicateSearchKey ? duplicateMatches : []
        return remote + bundledDuplicates.filter { local in !remote.contains(where: { $0.id == local.id }) }
    }


    private var canSave: Bool {
        let hasDestination = !region.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !municipality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasMarkedMainLocation = latitude != nil && longitude != nil && hasDestination
        let hasValidScope: Bool
        if kind == .place {
            hasValidScope = hasMarkedMainLocation
        } else {
            switch locationScope {
            case .single: hasValidScope = hasMarkedMainLocation
            case .multiple: hasValidScope = hasMarkedMainLocation && !additionalLocations.isEmpty
            case .regional: hasValidScope = !selectedRegions.isEmpty
            case .nationwide: hasValidScope = true
            }
        }
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (kind == .place || !preparation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) &&
        duplicateCheckedKey == duplicateSearchKey && !visibleDuplicates.contains(where: \.exact) &&
        photoData != nil && !isConvertingPhoto && selectedTags.count >= 3 &&
        hasValidScope && rightsConfirmed && experienceConfirmed && !isCheckingModeration &&
        ContributionModeration.textIssue(in: [title, defaultAuthorName, region, municipality, details, kind == .place ? "" : preparation, sourceReference, communityAttribution]) == nil
    }

    private var tagChoices: [CulturalKeyword] {
        CulturalKeyword.choices(for: kind)
    }

    private var titlePlaceholder: String {
        switch kind {
        case .recipe: return "Nombre del platillo"
        case .drink: return "Nombre de la bebida"
        case .place: return "Nombre del atractivo turístico"
        }
    }

    private var detailsPlaceholder: String {
        switch kind {
        case .recipe: return "¿Quién lo preparaba en tu familia? ¿Qué recuerdos o emociones te despierta?…"
        case .drink: return "¿Cuándo la compartías en familia? ¿Qué recuerdos o emociones te trae?…"
        case .place: return "¿Qué encontrará el visitante y qué hace especial este lugar?…"
        }
    }

    private var locationScopeDescription: String {
        switch locationScope {
        case .single: return "Añade el municipio o estado y marca un punto en el mapa."
        case .multiple: return "Marca el primer sitio y agrega todos los demás lugares donde se encuentra."
        case .regional: return "Selecciona las regiones donde se encuentra este platillo o bebida."
        case .nationwide: return "El aporte se mostrará en búsquedas y mapa como disponible en todo México."
        }
    }

    private var matchingStates: [String] {
        let query = MexicanStates.normalized(region)
        return MexicanStates.names.filter { query.isEmpty || MexicanStates.normalized($0).contains(query) }
    }

    private var municipalitySearchKey: String {
        guard originFocus == .municipality else { return "" }
        return region + "|" + municipality
    }

    private func municipalityName(for item: MKMapItem) -> String? {
        let placemark = item.placemark
        let candidates = [placemark.locality, placemark.subAdministrativeArea, item.name]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && MexicanStates.state(in: $0) == nil }
    }

    private func selectMunicipality(_ item: MKMapItem) {
        guard let name = municipalityName(for: item) else { return }
        originFocus = nil
        municipality = name
        region = MexicanStates.state(in: item.placemark.administrativeArea ?? "") ?? region
        latitude = nil
        longitude = nil
        municipalitySuggestions = []
    }

    private var originLocationSearch: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind == .place ? "UBICACIÓN" : "DE DÓNDE VIENE")
                .font(.system(size: 10, weight: .bold)).tracking(1.1)
                .foregroundStyle(AppColors.tinta.opacity(0.55))
            TextField("Buscar estado", text: $region)
                .textInputAutocapitalization(.words)
                .focused($originFocus, equals: .state)
                .submitLabel(.next)
                .onSubmit { originFocus = .municipality }
                .onChange(of: region) { _, _ in
                    if originFocus == .state {
                        municipality = ""
                        latitude = nil
                        longitude = nil
                    }
                }
            if originFocus == .state {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(matchingStates, id: \.self) { state in
                            Button {
                                if region != state {
                                    municipality = ""
                                    latitude = nil
                                    longitude = nil
                                }
                                region = state
                                originFocus = .municipality
                            } label: {
                                Label(state, systemImage: "map")
                                    .font(.subheadline)
                                    .foregroundStyle(AppColors.tinta)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
            Divider()
            TextField("Buscar municipio o comunidad", text: $municipality)
                .textInputAutocapitalization(.words)
                .focused($originFocus, equals: .municipality)
                .submitLabel(.done)
                .onSubmit { originFocus = nil }
                .onChange(of: municipality) { _, _ in
                    if originFocus == .municipality {
                        latitude = nil
                        longitude = nil
                    }
                }
            if originFocus == .municipality {
                if searchingMunicipalities { ProgressView().tint(AppColors.verde) }
                ForEach(municipalitySuggestions.indices, id: \.self) { index in
                    let item = municipalitySuggestions[index]
                    Button { selectMunicipality(item) } label: {
                        Label([municipalityName(for: item), item.placemark.administrativeArea]
                            .compactMap { $0 }.joined(separator: ", "), systemImage: "mappin.and.ellipse")
                            .font(.subheadline)
                            .foregroundStyle(AppColors.tinta)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                }
                let typedName = municipality.trimmingCharacters(in: .whitespacesAndNewlines)
                if !typedName.isEmpty {
                    Button {
                        originFocus = nil
                        latitude = nil
                        longitude = nil
                    } label: {
                        Label("Usar «\(typedName)»", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.verde)
                    }
                    .buttonStyle(.plain)
                }
                Text("Si no aparece, puedes usar el nombre que escribiste.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .task(id: municipalitySearchKey) {
            municipalitySuggestions = []
            searchingMunicipalities = false
            let query = municipality.trimmingCharacters(in: .whitespacesAndNewlines)
            guard originFocus == .municipality, query.count >= 2 else { return }
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
                try Task.checkCancellation()
                searchingMunicipalities = true
                defer { if !Task.isCancelled { searchingMunicipalities = false } }
                let selectedState = MexicanStates.state(in: region)
                var seen = Set<String>()
                var results: [MKMapItem] = []
                // A broader second query helps when MapKit omits locality for municipalities.
                let queries = selectedState.map { ["\(query), \($0), México", "\(query), México"] }
                    ?? ["\(query), México"]
                for search in queries {
                    try Task.checkCancellation()
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = search
                    request.resultTypes = .address
                    request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 23.63, longitude: -102.55),
                                                       span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 35))
                    guard let response = try? await MKLocalSearch(request: request).start() else { continue }
                    try Task.checkCancellation()
                    for item in response.mapItems {
                        guard item.placemark.countryCode == "MX",
                              let name = municipalityName(for: item) else { continue }
                        let foundState = MexicanStates.state(in: item.placemark.administrativeArea ?? "")
                        if let selectedState, let foundState, selectedState != foundState { continue }
                        let key = MexicanStates.normalized(name + "|" + (foundState ?? ""))
                        if seen.insert(key).inserted { results.append(item) }
                        if results.count == 5 { break }
                    }
                    if results.count == 5 { break }
                }
                municipalitySuggestions = results
            } catch {
                if !Task.isCancelled { municipalitySuggestions = [] }
            }
        }
    }

    private var touristPlaceSearch: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(AppColors.verde)
                TextField("Busca un sitio turístico", text: $placeSearchQuery)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($placeSearchFocused)
                if isSearchingPlaces {
                    ProgressView().tint(AppColors.verde)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !placeSearchResults.isEmpty {
                VStack(spacing: 0) {
                    ForEach(placeSearchResults.indices, id: \.self) { index in
                        let mapItem = placeSearchResults[index]
                        Button { selectTouristPlace(mapItem) } label: {
                            HStack(alignment: .top, spacing: 11) {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundStyle(AppColors.chile)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(mapItem.name ?? "Lugar turístico")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppColors.tinta)
                                        .multilineTextAlignment(.leading)
                                    Text(placeSubtitle(for: mapItem))
                                        .font(.caption)
                                        .foregroundStyle(AppColors.tinta.opacity(0.55))
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.left")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppColors.verde)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < placeSearchResults.count - 1 {
                            Divider().padding(.leading, 42)
                        }
                    }
                }
                .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if placeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 && !isSearchingPlaces {
                Text("No encontramos ese sitio. Puedes marcarlo manualmente en el mapa.")
                    .font(.caption)
                    .foregroundStyle(AppColors.tinta.opacity(0.56))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Busca un atractivo existente o colócalo tú mismo en el mapa.")
                    .font(.caption)
                    .foregroundStyle(AppColors.tinta.opacity(0.56))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .task(id: placeSearchQuery) {
            let query = placeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard query.count >= 3 else {
                placeSearchResults = []
                isSearchingPlaces = false
                return
            }
            isSearchingPlaces = true
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }

            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = "\(query), México"
            request.region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
                span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 30)
            )
            let response = try? await MKLocalSearch(request: request).start()
            guard !Task.isCancelled else { return }
            placeSearchResults = (response?.mapItems ?? []).filter { mapItem in
                let coordinate = mapItem.placemark.coordinate
                return mapItem.placemark.isoCountryCode == "MX" ||
                    (coordinate.latitude >= 14 && coordinate.latitude <= 33 && coordinate.longitude >= -119 && coordinate.longitude <= -86)
            }
            isSearchingPlaces = false
        }
    }

    private func selectTouristPlace(_ mapItem: MKMapItem) {
        title = mapItem.name ?? title
        municipality = mapItem.placemark.locality ?? mapItem.placemark.subLocality ?? municipality
        region = mapItem.placemark.administrativeArea ?? region
        latitude = mapItem.placemark.coordinate.latitude
        longitude = mapItem.placemark.coordinate.longitude
        placeSearchFocused = false
        placeSearchResults = []
        placeSearchQuery = ""
    }

    private func placeSubtitle(for mapItem: MKMapItem) -> String {
        [mapItem.placemark.locality, mapItem.placemark.administrativeArea]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    contributionHeader
                        .padding(.top, 12)

                    categorySection

                    photoSection

                    locationSection

                    detailsSection

                    preparationSection

                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeading("Fuentes y respeto cultural", eyebrow: "05")
                        Text("Reconoce a quienes mantienen esta tradición. Comparte únicamente información y fotos que tengas permiso de publicar.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        TextField("Fuente pública o referencia (opcional)", text: $sourceReference)
                            .textFieldStyle(.roundedBorder)
                        TextField("Comunidad o autor con permiso (opcional)", text: $communityAttribution)
                            .textFieldStyle(.roundedBorder)
                        Toggle("Requiere revisión cultural especial", isOn: $culturalReviewFlag)
                        Text("Marca esta opción si intervienen conocimientos comunitarios o contenido sensible. Evita publicar conocimientos reservados.")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle(kind == .place ? "He visitado este lugar" : "He probado este platillo o bebida", isOn: $experienceConfirmed)
                        Text("Confirma tu experiencia personal para que un aporte original aprobado cuente en tu nivel cultural.")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("Tengo permiso para compartir la foto y el contenido", isOn: $rightsConfirmed)
                    }

                    ModerationNotice(fields: [title, defaultAuthorName, region, municipality, details, kind == .place ? "" : preparation, sourceReference, communityAttribution])

                    Label("Tu aporte se envía al equipo de moderación. Será visible cuando se apruebe.", systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 16)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background {
                PremiumPageBackground()
            }
            .tint(AppColors.verde)
            .navigationTitle("Comparte cultura")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await publishContribution() }
                    } label: {
                        if isCheckingModeration {
                            ProgressView().tint(AppColors.verde)
                        } else {
                            Text("Publicar")
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(canSave ? AppColors.verde : .secondary)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingMapPicker) {
                MapLocationPicker(latitude: $latitude, longitude: $longitude)
            }
            .sheet(isPresented: $showingAdditionalLocationEditor) {
                AdditionalLocationEditor { location in
                    additionalLocations.append(location)
                }
            }
            .sheet(item: $originTarget) { target in
                OriginProposalEditor(target: target)
            }
            .task(id: duplicateSearchKey + "|" + String(duplicateRetry)) {
                duplicateCheckedKey = ""
                duplicateMatches = []
                duplicateError = nil
                let key = duplicateSearchKey
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard name.count >= 3 else { return }
                do {
                    try await Task.sleep(for: .milliseconds(350))
                    let matches = try await RemoteCommunity.shared.similarPosts(kind: kind, title: name,
                                                                                 region: region, municipality: municipality)
                    guard !Task.isCancelled, key == duplicateSearchKey else { return }
                    duplicateMatches = matches
                    duplicateCheckedKey = key
                } catch {
                    if !Task.isCancelled && key == duplicateSearchKey { duplicateError = error.localizedDescription }
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await preparePhoto(item) }
            }
            .alert("Revisión de publicación", isPresented: $showingModerationAlert) {
                Button("Entendido", role: .cancel) { }
            } message: {
                Text(moderationMessage)
            }
        }
    }

    @MainActor
    private func publishContribution() async {
        guard let photoData else { return }
        if let issue = ContributionModeration.textIssue(in: [title, defaultAuthorName, region, municipality, details, kind == .place ? "" : preparation, sourceReference, communityAttribution]) {
            moderationMessage = issue
            showingModerationAlert = true
            return
        }

        guard canSave else { return }
        isCheckingModeration = true
        let issue = await Task.detached(priority: .userInitiated) {
            ContributionModeration.imageIssue(in: photoData)
        }.value
        isCheckingModeration = false
        if let issue {
            moderationMessage = issue
            showingModerationAlert = true
            return
        }

        let contribution = CommunityContribution(
            kind: kind,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            region: kind != .place && locationScope == .regional ? MexicoMacroregion.allCases.filter { selectedRegions.contains($0) }.map(\.title).joined(separator: ", ") :
                (locationScope == .nationwide && kind != .place ? "Todo México" : region.trimmingCharacters(in: .whitespacesAndNewlines)),
            details: details.trimmingCharacters(in: .whitespacesAndNewlines),
            preparation: kind == .place ? nil : preparation.trimmingCharacters(in: .whitespacesAndNewlines),
            municipality: kind != .place && (locationScope == .nationwide || locationScope == .regional) ? nil : municipality.trimmingCharacters(in: .whitespacesAndNewlines),
            authorName: defaultAuthorName.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: kind != .place && (locationScope == .nationwide || locationScope == .regional) ? nil : latitude,
            longitude: kind != .place && (locationScope == .nationwide || locationScope == .regional) ? nil : longitude,
            photoData: photoData,
            tags: tagChoices.map(\.title).filter { selectedTags.contains($0) },
            ownerID: defaultOwnerID,
            additionalLocations: kind != .place && locationScope == .multiple ? additionalLocations : [],
            isNationwide: kind != .place && locationScope == .nationwide,
            macroregions: kind != .place && locationScope == .regional ? MexicoMacroregion.allCases.filter { selectedRegions.contains($0) } : []
        )
        contribution.sourceReference = sourceReference.trimmingCharacters(in: .whitespacesAndNewlines)
        contribution.communityAttribution = communityAttribution.trimmingCharacters(in: .whitespacesAndNewlines)
        contribution.culturalReviewFlag = culturalReviewFlag
        contribution.rightsConfirmed = rightsConfirmed
        contribution.experienceConfirmed = experienceConfirmed
        isCheckingModeration = true
        do {
            try await onSave(contribution)
            dismiss()
        } catch {
            moderationMessage = error.localizedDescription
            showingModerationAlert = true
        }
        isCheckingModeration = false
    }

    private var contributionHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("TU HISTORIA, EN IMÁGENES")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.3)
                        .foregroundStyle(AppColors.oro)
                    Text("Comparte algo\nque merece quedarse.")
                        .font(.system(size: 28, weight: .semibold, design: .serif))
                        .tracking(-0.6)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle().fill(Color(red: 0.09, green: 0.16, blue: 0.14))
                    Circle().strokeBorder(AgaveEmblem.jade.opacity(0.45), lineWidth: 1)
                    AgaveEmblem().padding(8)
                }
                .frame(width: 66, height: 66)
                .accessibilityHidden(true)
            }
            Text("Una receta, bebida o atractivo turístico de México.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.78))
        }
        .padding(18)
        .background {
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [Color(red: 0.19, green: 0.10, blue: 0.15),
                                        Color(red: 0.35, green: 0.15, blue: 0.23),
                                        Color(red: 0.13, green: 0.13, blue: 0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                MexicaGlyphPattern(ink: AgaveEmblem.jade)
                    .frame(width: 145)
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(AgaveEmblem.jade.opacity(0.28), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var locationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("De dónde viene", eyebrow: "02")
            VStack(spacing: 0) {
                if kind != .place {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("ALCANCE DE LA UBICACIÓN")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(AppColors.tinta.opacity(0.5))
                        Picker("Alcance", selection: $locationScope) {
                            ForEach(ContributionLocationScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(locationScopeDescription)
                            .font(.caption)
                            .foregroundStyle(AppColors.tinta.opacity(0.55))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    Divider().padding(.leading, 16)
                }

                if kind == .place {
                    touristPlaceSearch
                    Divider().padding(.leading, 16)
                }
                if kind != .place && locationScope == .regional {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(MexicoMacroregion.allCases) { area in
                            Button {
                                if selectedRegions.contains(area) { selectedRegions.remove(area) }
                                else { selectedRegions.insert(area) }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "map")
                                        .foregroundStyle(AppColors.chile)
                                    Text("En el \(area.title.lowercased()) de México")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppColors.tinta)
                                    Spacer()
                                    Image(systemName: selectedRegions.contains(area) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selectedRegions.contains(area) ? AppColors.verde : .secondary)
                                }
                                .padding(12)
                                .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 13))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedRegions.contains(area) ? [.isSelected] : [])
                        }
                        Text("Puedes elegir varias regiones. El mapa mostrará zonas aproximadas.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(16)
                } else if kind == .place || locationScope != .nationwide {
                    originLocationSearch
                    Divider().padding(.leading, 16)
                    Button { showingMapPicker = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "map")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(AppColors.chile)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(latitude == nil ? (kind == .place ? "Marcar punto turístico" : "Marcar esta ubicación") : "Ubicación principal marcada")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppColors.tinta)
                                Text(kind == .place ? "Un solo punto para este lugar" : "Este punto aparecerá en el mapa")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: latitude == nil ? "arrow.up.right" : "checkmark.circle.fill")
                                .foregroundStyle(latitude == nil ? AppColors.chile : AppColors.verde)
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if kind == .place && latitude == nil {
                        Text("Comparte solo sitios visitables: monumentos, museos, paisajes o atractivos culturales.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }

                    if kind != .place && locationScope == .multiple {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(additionalLocations) { location in
                                HStack(spacing: 8) {
                                    Image(systemName: "mappin.circle.fill").foregroundStyle(AppColors.verde)
                                    Text(location.displayName).font(.caption.weight(.medium)).foregroundStyle(AppColors.tinta)
                                    Spacer(minLength: 0)
                                    Button {
                                        additionalLocations.removeAll { $0.id == location.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.tinta.opacity(0.42))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Quitar ubicación")
                                }
                            }
                            Button { showingAdditionalLocationEditor = true } label: {
                                Label("Añadir otra ubicación", systemImage: "plus.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppColors.verde)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 5)
                        .padding(.bottom, 14)
                    } else if kind != .place && latitude == nil {
                        Text("Marca el punto donde se encuentra este platillo o bebida.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                    }
                } else {
                    Label("Este platillo o bebida se mostrará como disponible en todo México.", systemImage: "map.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppColors.verde)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                }
            }
            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    @ViewBuilder private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading(kind == .place ? "La historia" : "Historia y recuerdos", eyebrow: "03")
            TextEditor(text: $details)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 140)
                .padding(12)
                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))
                .overlay(alignment: .topLeading) {
                    if details.isEmpty {
                        Text(detailsPlaceholder)
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 17)
                            .padding(.vertical, 20)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    @ViewBuilder private var categorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("¿Qué vas a compartir?", eyebrow: "01")
            VStack(spacing: 0) {
                Picker("Categoría", selection: $kind) {
                    ForEach(ContributionKind.allCases) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .tint(AppColors.verde)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .onChange(of: kind) { _, newKind in
                    experienceConfirmed = false
                    selectedTags.removeAll()
                    if newKind == .place {
                        locationScope = .single
                        additionalLocations.removeAll()
                    }
                }
                Divider().padding(.leading, 16)
                TextField(titlePlaceholder, text: $title)
                    .textInputAutocapitalization(.words)
                    .padding(16)
                duplicateSuggestions.padding(.horizontal, 12)
                HStack {
                    Text("Palabras clave")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.tinta)
                    Spacer()
                    Text("\(selectedTags.count) seleccionadas")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(selectedTags.count >= 3 ? AppColors.verde : .secondary)
                }
                .padding(.horizontal, 16)
                Text("Elige al menos 3 que describan tu publicación.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 7)], alignment: .leading, spacing: 7) {
                    ForEach(tagChoices) { tag in
                        let isSelected = selectedTags.contains(tag.title)
                        Button {
                            if isSelected { selectedTags.remove(tag.title) } else { selectedTags.insert(tag.title) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tag.symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(tag.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(isSelected ? AppColors.crema : AppColors.tinta.opacity(0.76))
                            .padding(.horizontal, 9)
                            .frame(minHeight: 36)
                            .background(isSelected ? AppColors.verde : AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
                Divider().padding(.leading, 16)
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.fill")
                        .foregroundStyle(AppColors.verde)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Se publicará en tu perfil")
                            .font(.caption)
                            .foregroundStyle(AppColors.tinta.opacity(0.55))
                        Text(defaultAuthorName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppColors.tinta)
                    }
                    Spacer()
                }
                .padding(16)
            }
            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    @ViewBuilder private var preparationSection: some View {
        if kind != .place {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading("Preparación", eyebrow: "04")
                Text("Comparte brevemente los ingredientes y los pasos principales.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextEditor(text: $preparation)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 140)
                    .padding(12)
                    .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 22))
                    .overlay(alignment: .topLeading) {
                        if preparation.isEmpty {
                            Text("Ingredientes, cantidades y pasos breves…")
                                .font(.body).foregroundStyle(.tertiary)
                                .padding(.horizontal, 17).padding(.vertical, 20)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
    }

    @ViewBuilder private var duplicateSuggestions: some View {
        let count = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        let matches = visibleDuplicates
        let hasExact = matches.contains(where: \.exact)
        if count > 0 && count < 3 {
            Text("Escribe al menos 3 caracteres para buscar.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.bottom, 8)
        } else if count >= 3 {
            if !matches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label(hasExact ? "Ya está en el catálogo" : "¿Es uno de estos elementos?",
                          systemImage: hasExact ? "checkmark.circle" : "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.tinta)
                    Text(hasExact ? "Abre la publicación para añadir fotos, comentarios o una experiencia." :
                                    "Abre una sugerencia si coincide con lo que quieres compartir.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(matches) { match in
                        VStack(alignment: .leading, spacing: 8) {
                        Button {
                            onOpenExisting(match.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(match.title).font(.subheadline.weight(.semibold))
                                    Text([match.municipality, match.region].filter { !$0.isEmpty }.joined(separator: ", "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Abrir").font(.caption.weight(.semibold)).foregroundStyle(AppColors.verde)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(AppColors.tinta)
                            .padding(12)
                            .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        if kind != .place && match.status == "published" {
                            Button {
                                originTarget = match
                            } label: {
                                Label("Proponer otro origen", systemImage: "map")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.leading, 12)
                        }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 20))
            }
            if duplicateError != nil && !hasExact {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(matches.isEmpty ? "No se pudo consultar el catálogo en línea." :
                                          "Sugerencias del catálogo incluido.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button("Reintentar") { duplicateRetry += 1 }
                        .font(.caption.weight(.semibold))
                }
            } else if matches.isEmpty && duplicateCheckedKey != duplicateSearchKey {
                ProgressView("Buscando coincidencias…").font(.caption)
            }
        }
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeading("Foto de portada", eyebrow: "OBLIGATORIA")
                Spacer(minLength: 4)
                if photoData != nil {
                    Label("Lista", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColors.verde)
                }
            }
            PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                ZStack(alignment: .bottomLeading) {
                    if let photoData, let image = UIImage(data: photoData) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 230)
                            .clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                        Label("Cambiar foto", systemImage: "arrow.triangle.2.circlepath.camera")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(16)
                    } else {
                        VStack(spacing: 12) {
                            if isConvertingPhoto {
                                ProgressView().tint(AppColors.verde).scaleEffect(1.15)
                                Text("Preparando tu foto…")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(AppColors.tinta)
                            } else {
                                Image(systemName: "plus.viewfinder")
                                    .font(.system(size: 31, weight: .light))
                                    .foregroundStyle(AppColors.verde)
                                Text("Agregar una foto")
                                    .font(.headline)
                                    .foregroundStyle(AppColors.tinta)
                                Text("Toca para elegir desde tu fototeca")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .background(AppColors.crema)
                    }
                }
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(photoData == nil ? AppColors.oro.opacity(0.42) : .clear, style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                }
                .contentShape(RoundedRectangle(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(AppColors.chile)
                Text("Se optimiza automáticamente en JPEG al publicar.")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            if let photoError {
                Text(photoError)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 26))
        .shadow(color: AppColors.tinta.opacity(0.045), radius: 16, y: 7)
    }

    private func sectionHeading(_ title: String, eyebrow: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(AppColors.oro)
            Text(title)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(AppColors.tinta)
        }
    }

    @MainActor
    private func preparePhoto(_ item: PhotosPickerItem) async {
        isConvertingPhoto = true
        photoError = nil
        defer { isConvertingPhoto = false }
        do {
            guard let source = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: source) else {
                photoError = "No se pudo leer la imagen. Prueba con otra foto."
                photoData = nil
                return
            }

            let longestSide = max(image.size.width, image.size.height)
            let scale = min(1, 1600 / max(longestSide, 1))
            let targetSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: targetSize)
            let normalizedImage = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
            guard let jpeg = normalizedImage.jpegData(compressionQuality: 0.82) else {
                photoError = "No se pudo convertir la foto. Prueba con otra imagen."
                photoData = nil
                return
            }
            photoData = jpeg
        } catch {
            photoError = "No se pudo cargar la foto. Inténtalo de nuevo."
            photoData = nil
        }
    }
}

private struct OriginProposalEditor: View {
    @Environment(\.dismiss) private var dismiss
    let target: DuplicateMatch
    @State private var location: CulturalPlace?
    @State private var explanation = ""
    @State private var choosingLocation = false
    @State private var sending = false
    @State private var submitted = false
    @State private var error: String?

    private var valid: Bool {
        location != nil && !explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        ContributionModeration.textIssue(in: [explanation]) == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if submitted {
                    Section {
                        Label("Tu propuesta se envió a revisión.", systemImage: "checkmark.circle")
                    }
                } else {
                    Section {
                        Text(target.title).font(.headline)
                        Text("Propón otro lugar de origen para este elemento existente. Si solo lo probaste allí, añade una experiencia a la publicación.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Origen propuesto") {
                        Button { choosingLocation = true } label: {
                            Label(location?.displayName ?? "Elegir estado y municipio", systemImage: "mappin.and.ellipse")
                        }
                    }
                    Section("Historia o fuente") {
                        TextField("Explica por qué se considera un origen", text: $explanation, axis: .vertical)
                            .lineLimit(4...8)
                        ContributionModeration.textIssue(in: [explanation]).map { issue in
                            Text(issue).font(.footnote).foregroundStyle(.red)
                        }
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Proponer otro origen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(submitted ? "Cerrar" : "Cancelar") { dismiss() }.disabled(sending)
                }
                if !submitted {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Enviar") { Task { await submit() } }.disabled(!valid || sending)
                    }
                }
            }
            .sheet(isPresented: $choosingLocation) {
                AdditionalLocationEditor { location = $0 }
            }
            .interactiveDismissDisabled(sending)
        }
    }

    private func submit() async {
        guard let location, valid else { return }
        sending = true
        defer { sending = false }
        do {
            try await RemoteCommunity.shared.proposeOrigin(target.id, location: location, message: explanation)
            submitted = true
        } catch { self.error = error.localizedDescription }
    }
}

struct AdditionalLocationEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var region = ""
    @State private var municipality = ""
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var showingMapPicker = false
    @State private var locating = false
    @State private var locationMessage: String?
    @State private var usingMunicipalityCenter = false
    @State private var hasManualPin = false

    let onSave: (CulturalPlace) -> Void

    private var canSave: Bool {
        latitude != nil && longitude != nil && !region.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Estado", selection: Binding(
                        get: { region },
                        set: { state in
                            let keepPin = region.isEmpty && hasManualPin
                            region = state
                            municipality = ""
                            if !keepPin {
                                let reference = StateReferencePoints.coordinate(for: state)
                                latitude = reference?.latitude
                                longitude = reference?.longitude
                                hasManualPin = false
                            }
                            locationMessage = nil
                            locating = false
                        }
                    )) {
                        Text("Selecciona un estado").tag("")
                        ForEach(MexicanStates.names, id: \.self) { state in
                            Text(state).tag(state)
                        }
                    }
                    NavigationLink {
                        MunicipalitySelection(state: region) { name in
                            municipality = name
                            locationMessage = nil
                            if !hasManualPin {
                                latitude = nil
                                longitude = nil
                                usingMunicipalityCenter = false
                                Task { await locateMunicipality(name, in: region) }
                            }
                        }
                    } label: {
                        LabeledContent("Municipio o alcaldía (opcional)", value: municipality.isEmpty ? "Seleccionar" : municipality)
                    }
                    .disabled(region.isEmpty || locating)
                    if locating { ProgressView("Buscando ubicación…") }
                    if let locationMessage {
                        Text(locationMessage)
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Elegir estado")
                } footer: {
                    Text("También puedes marcar un punto en el mapa y detectar el estado automáticamente.")
                }
                Section {
                    Button { showingMapPicker = true } label: {
                        Label(latitude == nil ? "Elegir punto en el mapa" : "Ajustar punto en el mapa",
                              systemImage: "map")
                    }
                    .disabled(locating)
                } footer: {
                    Text(usingMunicipalityCenter
                         ? "Se guardará el centro aproximado del municipio. Puedes ajustar el punto."
                         : hasManualPin
                         ? "Punto elegido en el mapa. El estado se detecta automáticamente."
                         : "El estado es suficiente para guardar. Puedes añadir un municipio o un punto en el mapa.")
                }
            }
            .scrollContentBackground(.hidden)
            .background { PremiumPageBackground() }
            .navigationTitle("Otra ubicación")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Añadir") {
                        let location = CulturalPlace(
                            id: UUID().uuidString,
                            municipality: municipality.isEmpty ? "Cobertura aproximada" : municipality,
                            region: region.trimmingCharacters(in: .whitespacesAndNewlines),
                            latitude: latitude ?? 0,
                            longitude: longitude ?? 0
                        )
                        onSave(location)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave || locating)
                }
            }
            .sheet(isPresented: $showingMapPicker) {
                MapLocationPicker(latitude: $latitude, longitude: $longitude,
                                  searchRegion: region, municipality: municipality) {
                    let lat = latitude
                    let lon = longitude
                    hasManualPin = true
                    usingMunicipalityCenter = false
                    region = ""
                    municipality = ""
                    locationMessage = "Punto seleccionado en el mapa."
                    locating = true
                    Task { await identifyMapLocation(latitude: lat, longitude: lon) }
                }
            }
        }
        .tint(AppColors.verde)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func locateMunicipality(_ name: String, in state: String) async {
        locating = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "\(name), \(state), México"
        request.resultTypes = .address
        let response = try? await MKLocalSearch(request: request).start()
        guard region == state, municipality == name, latitude == nil else { return }
        defer { locating = false }
        let result = response?.mapItems.first {
            let place = $0.placemark
            let names = [place.locality, place.subAdministrativeArea, $0.name].compactMap { $0 }
            return place.countryCode == "MX" &&
                MexicanStates.state(in: place.administrativeArea ?? "") == state &&
                names.contains { MexicanStates.normalized($0) == MexicanStates.normalized(name) }
        }
        if let result {
            latitude = result.placemark.coordinate.latitude
            longitude = result.placemark.coordinate.longitude
            usingMunicipalityCenter = true
        } else {
            municipality = ""
            let reference = StateReferencePoints.coordinate(for: state)
            latitude = reference?.latitude
            longitude = reference?.longitude
            locationMessage = "No se pudo localizar el municipio. Puedes guardar solo el estado o marcar un punto."
        }
    }

    private func identifyMapLocation(latitude lat: Double?, longitude lon: Double?) async {
        guard let lat, let lon else { locating = false; return }
        let places = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon))
        guard latitude == lat, longitude == lon else { return }
        defer { locating = false }
        if let place = places?.first, place.isoCountryCode != nil && place.isoCountryCode != "MX" {
            latitude = nil
            longitude = nil
            hasManualPin = false
            locationMessage = "Elige un punto dentro de México."
        } else if let place = places?.first, let state = MexicanStates.state(in: place.administrativeArea ?? ""),
           place.isoCountryCode == "MX" {
            region = state
            let candidates = [place.subAdministrativeArea, place.locality].compactMap { $0 }
            municipality = MexicanMunicipalities.names(in: state).first { name in
                candidates.contains { MexicanStates.normalized($0) == MexicanStates.normalized(name) }
            } ?? ""
            locationMessage = municipality.isEmpty ? "Selecciona el municipio del punto marcado." : "Punto y municipio identificados."
        } else {
            locationMessage = "No se pudo identificar el municipio. Confirma el estado y municipio del punto."
        }
    }
}

// Approximate state reference points from the bundled regional catalog.
enum StateReferencePoints {
    private static let points: [String: (Double, Double)] = [
        "Aguascalientes": (21.8818, -102.2916),
        "Baja California": (32.6245, -115.4523),
        "Baja California Sur": (24.1426, -110.3128),
        "Campeche": (19.8301, -90.5349),
        "Chiapas": (16.7516, -93.1021),
        "Chihuahua": (28.633, -106.0691),
        "Ciudad de México": (19.4326, -99.1332),
        "Estado de México": (19.2826, -99.6557),
        "Coahuila": (25.4383, -100.9737),
        "Nuevo León": (25.6866, -100.3161),
        "Colima": (19.2433, -103.724),
        "Durango": (24.0277, -104.6532),
        "Guanajuato": (21.019, -101.2574),
        "Guerrero": (17.5515, -99.5006),
        "Hidalgo": (20.1011, -98.7591),
        "Puebla": (19.0414, -98.2063),
        "Tlaxcala": (19.3182, -98.2375),
        "Jalisco": (20.6597, -103.3496),
        "Michoacán": (19.706, -101.195),
        "Morelos": (18.9242, -99.2216),
        "Nayarit": (21.5042, -104.8946),
        "Sinaloa": (24.8091, -107.394),
        "Oaxaca": (17.0732, -96.7266),
        "Querétaro": (20.5888, -100.3899),
        "Quintana Roo": (18.5001, -88.2961),
        "Yucatán": (20.9674, -89.5926),
        "San Luis Potosí": (22.1565, -100.9855),
        "Sonora": (29.0729, -110.9559),
        "Tabasco": (17.9895, -92.9475),
        "Tamaulipas": (23.7369, -99.1411),
        "Veracruz": (19.5438, -96.9102),
        "Zacatecas": (22.7709, -102.5832),
    ]

    static func coordinate(for state: String) -> CLLocationCoordinate2D? {
        guard let point = points[state] else { return nil }
        return CLLocationCoordinate2D(latitude: point.0, longitude: point.1)
    }
}

private struct MunicipalitySelection: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let state: String
    let onSelect: (String) -> Void

    private var results: [String] {
        let names = MexicanMunicipalities.names(in: state)
        let search = MexicanStates.normalized(query)
        return search.isEmpty ? names : names.filter { MexicanStates.normalized($0).contains(search) }
    }

    var body: some View {
        List {
            if results.isEmpty {
                Text("No hay municipios que coincidan.").foregroundStyle(.secondary)
            }
            ForEach(results, id: \.self) { name in
                Button {
                    onSelect(name)
                    dismiss()
                } label: {
                    Text(name).foregroundStyle(AppColors.tinta)
                }
            }
        }
        .searchable(text: $query, prompt: "Buscar municipio")
        .navigationTitle(state)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// INEGI Catálogo Único de Claves Geoestadísticas, wscatgeo/v2/mgem (municipalities and alcaldías).
// https://www.inegi.org.mx/servicios/catalogoUnico.html
private enum MexicanMunicipalities {
    private static let entries: [String: String] = [
        "Aguascalientes": "Aguascalientes|Asientos|Calvillo|Cosío|Jesús María|Pabellón de Arteaga|Rincón de Romos|San José de Gracia|Tepezalá|El Llano|San Francisco de los Romo",
        "Baja California": "Ensenada|Mexicali|Tecate|Tijuana|Playas de Rosarito|San Quintín|San Felipe",
        "Baja California Sur": "Comondú|Mulegé|La Paz|Los Cabos|Loreto",
        "Campeche": "Calkiní|Campeche|Carmen|Champotón|Hecelchakán|Hopelchén|Palizada|Tenabo|Escárcega|Calakmul|Candelaria|Seybaplaya|Dzitbalché",
        "Coahuila": "Abasolo|Acuña|Allende|Arteaga|Candela|Castaños|Cuatro Ciénegas|Escobedo|Francisco I. Madero|Frontera|General Cepeda|Guerrero|Hidalgo|Jiménez|Juárez|Lamadrid|Matamoros|Monclova|Morelos|Múzquiz|Nadadores|Nava|Ocampo|Parras|Piedras Negras|Progreso|Ramos Arizpe|Sabinas|Sacramento|Saltillo|San Buenaventura|San Juan de Sabinas|San Pedro|Sierra Mojada|Torreón|Viesca|Villa Unión|Zaragoza",
        "Colima": "Armería|Colima|Comala|Coquimatlán|Cuauhtémoc|Ixtlahuacán|Manzanillo|Minatitlán|Tecomán|Villa de Álvarez",
        "Chiapas": "Acacoyagua|Acala|Acapetahua|Altamirano|Amatán|Amatenango de la Frontera|Amatenango del Valle|Ángel Albino Corzo|Arriaga|Bejucal de Ocampo|Bella Vista|Berriozábal|Bochil|El Bosque|Cacahoatán|Catazajá|Cintalapa de Figueroa|Coapilla|Comitán de Domínguez|La Concordia|Copainalá|Chalchihuitán|Chamula|Chanal|Chapultenango|Chenalhó|Chiapa de Corzo|Chiapilla|Chicoasén|Chicomuselo|Chilón|Escuintla|Francisco León|Frontera Comalapa|Frontera Hidalgo|La Grandeza|Huehuetán|Huixtán|Huitiupán|Huixtla|La Independencia|Ixhuatán|Ixtacomitán|Ixtapa|Ixtapangajoya|Jiquipilas|Jitotol|Juárez|Larráinzar|La Libertad|Mapastepec|Las Margaritas|Mazapa de Madero|Mazatán|Metapa|Mitontic|Motozintla|Nicolás Ruíz|Ocosingo|Ocotepec|Ocozocoautla de Espinosa|Ostuacán|Osumacinta|Oxchuc|Palenque|Pantelhó|Pantepec|Pichucalco|Pijijiapan|El Porvenir|Villa Comaltitlán|Pueblo Nuevo Solistahuacán|Rayón|Reforma|Las Rosas|Sabanilla|Salto de Agua|San Cristóbal de las Casas|San Fernando|Siltepec|Simojovel|Sitalá|Socoltenango|Solosuchiapa|Soyaló|Suchiapa|Suchiate|Sunuapa|Tapachula|Tapalapa|Tapilula|Tecpatán|Tenejapa|Teopisca|Tila|Tonalá|Totolapa|La Trinitaria|Tumbalá|Tuxtla Gutiérrez|Tuxtla Chico|Tuzantán|Tzimol|Unión Juárez|Venustiano Carranza|Villa Corzo|Villaflores|Yajalón|San Lucas|Zinacantán|San Juan Cancuc|Aldama|Benemérito de las Américas|Maravilla Tenejapa|Marqués de Comillas|Montecristo de Guerrero|San Andrés Duraznal|Santiago el Pinar|Capitán Luis Ángel Vidal|Rincón Chamula San Pedro|El Parral|Emiliano Zapata|Mezcalapa|Honduras de la Sierra",
        "Chihuahua": "Ahumada|Aldama|Allende|Aquiles Serdán|Ascensión|Bachíniva|Balleza|Batopilas de Manuel Gómez Morín|Bocoyna|Buenaventura|Camargo|Carichí|Casas Grandes|Coronado|Coyame del Sotol|La Cruz|Cuauhtémoc|Cusihuiriachi|Chihuahua|Chínipas|Delicias|Dr. Belisario Domínguez|Galeana|Santa Isabel|Gómez Farías|Gran Morelos|Guachochi|Guadalupe|Guadalupe y Calvo|Guazapares|Guerrero|Hidalgo del Parral|Huejotitán|Ignacio Zaragoza|Janos|Jiménez|Juárez|Julimes|López|Madera|Maguarichi|Manuel Benavides|Matachí|Matamoros|Meoqui|Morelos|Moris|Namiquipa|Nonoava|Nuevo Casas Grandes|Ocampo|Ojinaga|Praxedis G. Guerrero|Riva Palacio|Rosales|Valle del Rosario|San Francisco de Borja|San Francisco de Conchos|San Francisco del Oro|Santa Bárbara|Satevó|Saucillo|Temósachic|El Tule|Urique|Uruachi|Valle de Zaragoza",
        "Ciudad de México": "Azcapotzalco|Coyoacán|Cuajimalpa de Morelos|Gustavo A. Madero|Iztacalco|Iztapalapa|La Magdalena Contreras|Milpa Alta|Álvaro Obregón|Tláhuac|Tlalpan|Xochimilco|Benito Juárez|Cuauhtémoc|Miguel Hidalgo|Venustiano Carranza",
        "Durango": "Canatlán|Canelas|Coneto de Comonfort|Cuencamé|Durango|General Simón Bolívar|Gómez Palacio|Guadalupe Victoria|Guanaceví|Hidalgo|Indé|Lerdo|Mapimí|Mezquital|Nazas|Nombre de Dios|Ocampo|El Oro|Otáez|Pánuco de Coronado|Peñón Blanco|Poanas|Pueblo Nuevo|Rodeo|San Bernardo|San Dimas|San Juan de Guadalupe|San Juan del Río|San Luis del Cordero|San Pedro del Gallo|Santa Clara|Santiago Papasquiaro|Súchil|Tamazula|Tepehuanes|Tlahualilo|Topia|Vicente Guerrero|Nuevo Ideal",
        "Guanajuato": "Abasolo|Acámbaro|San Miguel de Allende|Apaseo el Alto|Apaseo el Grande|Atarjea|Celaya|Manuel Doblado|Comonfort|Coroneo|Cortazar|Cuerámaro|Doctor Mora|Dolores Hidalgo Cuna de la Independencia Nacional|Guanajuato|Huanímaro|Irapuato|Jaral del Progreso|Jerécuaro|León|Moroleón|Ocampo|Pénjamo|Pueblo Nuevo|Purísima del Rincón|Romita|Salamanca|Salvatierra|San Diego de la Unión|San Felipe|San Francisco del Rincón|San José de Iturbide|San Luis de la Paz|Santa Catarina|Santa Cruz de Juventino Rosas|Santiago Maravatío|Silao de la Victoria|Tarandacuao|Tarimoro|Tierra Blanca|Uriangato|Valle de Santiago|Victoria|Villagrán|Xichú|Yuriria",
        "Guerrero": "Acapulco de Juárez|Ahuacuotzingo|Ajuchitlán del Progreso|Alcozauca de Guerrero|Alpoyeca|Apaxtla de Castrejón|Arcelia|Atenango del Río|Atlamajalcingo del Monte|Atlixtac|Atoyac de Álvarez|Ayutla de los Libres|Azoyú|Benito Juárez|Buenavista de Cuéllar|Coahuayutla de José María Izazaga|Cocula|Copala|Copalillo|Copanatoyac|Coyuca de Benítez|Coyuca de Catalán|Cuajinicuilapa|Cualác|Cuautepec|Cuetzala del Progreso|Cutzamala de Pinzón|Chilapa de Álvarez|Chilpancingo de los Bravo|Florencio Villarreal|General Canuto A. Neri|General Heliodoro Castillo|Huamuxtitlán|Huitzuco de los Figueroa|Iguala de la Independencia|Igualapa|Ixcateopan de Cuauhtémoc|Zihuatanejo de Azueta|Juan R. Escudero|Leonardo Bravo|Malinaltepec|Mártir de Cuilapan|Metlatónoc|Mochitlán|Olinalá|Ometepec|Pedro Ascencio Alquisiras|Petatlán|Pilcaya|Pungarabato|Quechultenango|San Luis Acatlán|San Marcos|San Miguel Totolapan|Taxco de Alarcón|Tecoanapa|Técpan de Galeana|Teloloapan|Tepecoacuilco de Trujano|Tetipac|Tixtla de Guerrero|Tlacoachistlahuaca|Tlacoapa|Tlalchapa|Tlalixtaquilla de Maldonado|Tlapa de Comonfort|Tlapehuala|La Unión de Isidoro Montes de Oca|Xalpatláhuac|Xochihuehuetlán|Xochistlahuaca|Zapotitlán Tablas|Zirándaro|Zitlala|Eduardo Neri|Acatepec|Marquelia|Cochoapa el Grande|José Joaquín de Herrera|Juchitán|Iliatenco|Las Vigas|Ñuu Savi|Santa Cruz del Rincón|San Nicolás",
        "Hidalgo": "Acatlán|Acaxochitlán|Actopan|Agua Blanca de Iturbide|Ajacuba|Alfajayucan|Almoloya|Apan|El Arenal|Atitalaquia|Atlapexco|Atotonilco el Grande|Atotonilco de Tula|Calnali|Cardonal|Cuautepec de Hinojosa|Chapantongo|Chapulhuacán|Chilcuautla|Eloxochitlán|Emiliano Zapata|Epazoyucan|Francisco I. Madero|Huasca de Ocampo|Huautla|Huazalingo|Huehuetla|Huejutla de Reyes|Huichapan|Ixmiquilpan|Jacala de Ledezma|Jaltocán|Juárez Hidalgo|Lolotla|Metepec|San Agustín Metzquititlán|Metztitlán|Mineral del Chico|Mineral del Monte|La Misión|Mixquiahuala de Juárez|Molango de Escamilla|Nicolás Flores|Nopala de Villagrán|Omitlán de Juárez|San Felipe Orizatlán|Pacula|Pachuca de Soto|Pisaflores|Progreso de Obregón|Mineral de la Reforma|San Agustín Tlaxiaca|San Bartolo Tutotepec|San Salvador|Santiago de Anaya|Santiago Tulantepec de Lugo Guerrero|Singuilucan|Tasquillo|Tecozautla|Tenango de Doria|Tepeapulco|Tepehuacán de Guerrero|Tepeji del Río de Ocampo|Tepetitlán|Tetepango|Villa de Tezontepec|Tezontepec de Aldama|Tianguistengo|Tizayuca|Tlahuelilpan|Tlahuiltepa|Tlanalapa|Tlanchinol|Tlaxcoapan|Tolcayuca|Tula de Allende|Tulancingo de Bravo|Xochiatipan|Xochicoatlán|Yahualica|Zacualtipán de Ángeles|Zapotlán de Juárez|Zempoala|Zimapán",
        "Jalisco": "Acatic|Acatlán de Juárez|Ahualulco de Mercado|Amacueca|Amatitán|Ameca|San Juanito de Escobedo|Arandas|El Arenal|Atemajac de Brizuela|Atengo|Atenguillo|Atotonilco el Alto|Atoyac|Autlán de Navarro|Ayotlán|Ayutla|La Barca|Bolaños|Cabo Corrientes|Casimiro Castillo|Cihuatlán|Zapotlán el Grande|Cocula|Colotlán|Concepción de Buenos Aires|Cuautitlán de García Barragán|Cuautla|Cuquío|Chapala|Chimaltitán|Chiquilistlán|Degollado|Ejutla|Encarnación de Díaz|Etzatlán|El Grullo|Guachinango|Guadalajara|Hostotipaquillo|Huejúcar|Huejuquilla el Alto|La Huerta|Ixtlahuacán de los Membrillos|Ixtlahuacán del Río|Jalostotitlán|Jamay|Jesús María|Jilotlán de los Dolores|Jocotepec|Juanacatlán|Juchitlán|Lagos de Moreno|El Limón|Magdalena|Santa María del Oro|La Manzanilla de la Paz|Mascota|Mazamitla|Mexticacán|Mezquitic|Mixtlán|Ocotlán|Ojuelos de Jalisco|Pihuamo|Poncitlán|Puerto Vallarta|Villa Purificación|Quitupan|El Salto|San Cristóbal de la Barranca|San Diego de Alejandría|San Juan de los Lagos|San Julián|San Marcos|San Martín de Bolaños|San Martín Hidalgo|San Miguel el Alto|Gómez Farías|San Sebastián del Oeste|Santa María de los Ángeles|Sayula|Tala|Talpa de Allende|Tamazula de Gordiano|Tapalpa|Tecalitlán|Tecolotlán|Techaluta de Montenegro|Tenamaxtlán|Teocaltiche|Teocuitatlán de Corona|Tepatitlán de Morelos|Tequila|Teuchitlán|Tizapán el Alto|Tlajomulco de Zúñiga|San Pedro Tlaquepaque|Tolimán|Tomatlán|Tonalá|Tonaya|Tonila|Totatiche|Tototlán|Tuxcacuesco|Tuxcueca|Tuxpan|Unión de San Antonio|Unión de Tula|Valle de Guadalupe|Valle de Juárez|San Gabriel|Villa Corona|Villa Guerrero|Villa Hidalgo|Cañadas de Obregón|Yahualica de González Gallo|Zacoalco de Torres|Zapopan|Zapotiltic|Zapotitlán de Vadillo|Zapotlán del Rey|Zapotlanejo|San Ignacio Cerro Gordo",
        "Estado de México": "Acambay de Ruíz Castañeda|Acolman|Aculco|Almoloya de Alquisiras|Almoloya de Juárez|Almoloya del Río|Amanalco|Amatepec|Amecameca|Apaxco|Atenco|Atizapán|Atizapán de Zaragoza|Atlacomulco|Atlautla|Axapusco|Ayapango|Calimaya|Capulhuac|Coacalco de Berriozábal|Coatepec Harinas|Cocotitlán|Coyotepec|Cuautitlán|Chalco|Chapa de Mota|Chapultepec|Chiautla|Chicoloapan|Chiconcuac|Chimalhuacán|Donato Guerra|Ecatepec de Morelos|Ecatzingo|Huehuetoca|Hueypoxtla|Huixquilucan|Isidro Fabela|Ixtapaluca|Ixtapan de la Sal|Ixtapan del Oro|Ixtlahuaca|Xalatlaco|Jaltenco|Jilotepec|Jilotzingo|Jiquipilco|Jocotitlán|Joquicingo|Juchitepec|Lerma|Malinalco|Melchor Ocampo|Metepec|Mexicaltzingo|Morelos|Naucalpan de Juárez|Nezahualcóyotl|Nextlalpan|Nicolás Romero|Nopaltepec|Ocoyoacac|Ocuilan|El Oro|Otumba|Otzoloapan|Otzolotepec|Ozumba|Papalotla|La Paz|Polotitlán|Rayón|San Antonio la Isla|San Felipe del Progreso|San Martín de las Pirámides|San Mateo Atenco|San Simón de Guerrero|Santo Tomás|Soyaniquilpan de Juárez|Sultepec|Tecámac|Tejupilco|Temamatla|Temascalapa|Temascalcingo|Temascaltepec|Temoaya|Tenancingo|Tenango del Aire|Tenango del Valle|Teoloyucan|Teotihuacán|Tepetlaoxtoc|Tepetlixpa|Tepotzotlán|Tequixquiac|Texcaltitlán|Texcalyacac|Texcoco|Tezoyuca|Tianguistenco|Timilpan|Tlalmanalco|Tlalnepantla de Baz|Tlatlaya|Toluca|Tonatico|Tultepec|Tultitlán|Valle de Bravo|Villa de Allende|Villa del Carbón|Villa Guerrero|Villa Victoria|Xonacatlán|Zacazonapan|Zacualpan|Zinacantepec|Zumpahuacán|Zumpango|Cuautitlán Izcalli|Valle de Chalco Solidaridad|Luvianos|San José del Rincón|Tonanitla",
        "Michoacán": "Acuitzio|Aguililla|Álvaro Obregón|Angamacutiro|Angangueo|Apatzingán|Aporo|Aquila|Ario|Arteaga|Briseñas|Buenavista|Carácuaro|Coahuayana|Coalcomán de Vázquez Pallares|Coeneo|Contepec|Copándaro|Cotija|Cuitzeo|Charapan|Charo|Chavinda|Cherán|Chilchota|Chinicuila|Chucándiro|Churintzio|Churumuco|Ecuandureo|Epitacio Huerta|Erongarícuaro|Gabriel Zamora|Hidalgo|La Huacana|Huandacareo|Huaniqueo|Huetamo|Huiramba|Indaparapeo|Irimbo|Ixtlán|Jacona|Jiménez|Jiquilpan|Juárez|Jungapeo|Lagunillas|Madero|Maravatío|Marcos Castellanos|Lázaro Cárdenas|Morelia|Morelos|Múgica|Nahuatzen|Nocupétaro|Nuevo Parangaricutiro|Nuevo Urecho|Numarán|Ocampo|Pajacuarán|Panindícuaro|Parácuaro|Paracho|Pátzcuaro|Penjamillo|Peribán|La Piedad|Purépero|Puruándiro|Queréndaro|Quiroga|Cojumatlán de Régules|Los Reyes|Sahuayo|San Lucas|Santa Ana Maya|Salvador Escalante|Senguio|Susupuato|Tacámbaro|Tancítaro|Tangamandapio|Tangancícuaro|Tanhuato|Taretan|Tarímbaro|Tepalcatepec|Tingambato|Tingüindín|Tiquicheo de Nicolás Romero|Tlalpujahua|Tlazazalca|Tocumbo|Tumbiscatío|Turicato|Tuxpan|Tuzantla|Tzintzuntzan|Tzitzio|Uruapan|Venustiano Carranza|Villamar|Vista Hermosa|Yurécuaro|Zacapu|Zamora|Zináparo|Zinapécuaro|Ziracuaretiro|Zitácuaro|José Sixto Verduzco",
        "Morelos": "Amacuzac|Atlatlahucan|Axochiapan|Ayala|Coatlán del Río|Cuautla|Cuernavaca|Emiliano Zapata|Huitzilac|Jantetelco|Jiutepec|Jojutla|Jonacatepec de Leandro Valle|Mazatepec|Miacatlán|Ocuituco|Puente de Ixtla|Temixco|Tepalcingo|Tepoztlán|Tetecala|Tetela del Volcán|Tlalnepantla|Tlaltizapán de Zapata|Tlaquiltenango|Tlayacapan|Totolapan|Xochitepec|Yautepec|Yecapixtla|Zacatepec|Zacualpan de Amilpas|Temoac|Coatetelco|Xoxocotla|Hueyapan",
        "Nayarit": "Acaponeta|Ahuacatlán|Amatlán de Cañas|Compostela|Huajicori|Ixtlán del Río|Jala|Xalisco|Del Nayar|Rosamorada|Ruiz|San Blas|San Pedro Lagunillas|Santa María del Oro|Santiago Ixcuintla|Tecuala|Tepic|Tuxpan|La Yesca|Bahía de Banderas",
        "Nuevo León": "Abasolo|Agualeguas|Los Aldamas|Allende|Anáhuac|Apodaca|Aramberri|Bustamante|Cadereyta Jiménez|El Carmen|Cerralvo|Ciénega de Flores|China|Doctor Arroyo|Doctor Coss|Doctor González|Galeana|García|San Pedro Garza García|General Bravo|General Escobedo|General Terán|General Treviño|General Zaragoza|General Zuazua|Guadalupe|Los Herreras|Higueras|Hualahuises|Iturbide|Juárez|Lampazos de Naranjo|Linares|Marín|Melchor Ocampo|Mier y Noriega|Mina|Montemorelos|Monterrey|Parás|Pesquería|Los Ramones|Rayones|Sabinas Hidalgo|Salinas Victoria|San Nicolás de los Garza|Hidalgo|Santa Catarina|Santiago|Vallecillo|Villaldama",
        "Oaxaca": "Abejones|Acatlán de Pérez Figueroa|Asunción Cacalotepec|Asunción Cuyotepeji|Asunción Ixtaltepec|Asunción Nochixtlán|Asunción Ocotlán|Asunción Tlacolulita|Ayotzintepec|El Barrio de la Soledad|Calihualá|Candelaria Loxicha|Ciénega de Zimatlán|Ciudad Ixtepec|Coatecas Altas|Coicoyán de las Flores|La Compañía|Concepción Buenavista|Concepción Pápalo|Constancia del Rosario|Cosolapa|Cosoltepec|Cuilápam de Guerrero|Cuyamecalco Villa de Zaragoza|Chahuites|Chalcatongo de Hidalgo|Chiquihuitlán de Benito Juárez|Heroica Ciudad de Ejutla de Crespo|Eloxochitlán de Flores Magón|El Espinal|Tamazulápam del Espíritu Santo|Fresnillo de Trujano|Guadalupe Etla|Guadalupe de Ramírez|Guelatao de Juárez|Guevea de Humboldt|Mesones Hidalgo|Villa Hidalgo Yalálag|Heroica Ciudad de Huajuapan de León|Huautepec|Huautla de Jiménez|Ixtlán de Juárez|Heroica Ciudad de Juchitán de Zaragoza|Loma Bonita|Magdalena Apazco|Magdalena Jaltepec|Santa Magdalena Jicotlán|Magdalena Mixtepec|Magdalena Ocotlán|Magdalena Peñasco|Magdalena Teitipac|Magdalena Tequisistlán|Magdalena Tlacotepec|Magdalena Zahuatlán|Mariscala de Juárez|Mártires de Tacubaya|Matías Romero Avendaño|Mazatlán Villa de Flores|Heroica Ciudad de Miahuatlán de Porfirio Díaz|Mixistlán de la Reforma|Monjas|Natividad|Nazareno Etla|Nejapa de Madero|Ixpantepec Nieves|Santiago Niltepec|Oaxaca de Juárez|Ocotlán de Morelos|La Pe|Pinotepa de Don Luis|Pluma Hidalgo|San José del Progreso|Putla Villa de Guerrero|Santa Catarina Quioquitani|Reforma de Pineda|La Reforma|Reyes Etla|Rojas de Cuauhtémoc|Salina Cruz|San Agustín Amatengo|San Agustín Atenango|San Agustín Chayuco|San Agustín de las Juntas|San Agustín Etla|San Agustín Loxicha|San Agustín Tlacotepec|San Agustín Yatareni|San Andrés Cabecera Nueva|San Andrés Dinicuiti|San Andrés Huaxpaltepec|San Andrés Huayápam|San Andrés Ixtlahuaca|San Andrés Lagunas|San Andrés Nuxiño|San Andrés Paxtlán|San Andrés Sinaxtla|San Andrés Solaga|San Andrés Teotilálpam|San Andrés Tepetlapa|San Andrés Yaá|San Andrés Zabache|San Andrés Zautla|San Antonino Castillo Velasco|San Antonino el Alto|San Antonino Monte Verde|San Antonio Acutla|San Antonio de la Cal|San Antonio Huitepec|San Antonio Nanahuatípam|San Antonio Sinicahua|San Antonio Tepetlapa|San Baltazar Chichicápam|San Baltazar Loxicha|San Baltazar Yatzachi el Bajo|San Bartolo Coyotepec|San Bartolomé Ayautla|San Bartolomé Loxicha|San Bartolomé Quialana|San Bartolomé Yucuañe|San Bartolomé Zoogocho|San Bartolo Soyaltepec|San Bartolo Yautepec|San Bernardo Mixtepec|Heroica Villa de San Blas Atempa|San Carlos Yautepec|San Cristóbal Amatlán|San Cristóbal Amoltepec|San Cristóbal Lachirioag|San Cristóbal Suchixtlahuaca|San Dionisio del Mar|San Dionisio Ocotepec|San Dionisio Ocotlán|San Esteban Atatlahuca|San Felipe Jalapa de Díaz|San Felipe Tejalápam|San Felipe Usila|San Francisco Cahuacuá|San Francisco Cajonos|San Francisco Chapulapa|San Francisco Chindúa|San Francisco del Mar|San Francisco Huehuetlán|San Francisco Ixhuatán|San Francisco Jaltepetongo|San Francisco Lachigoló|San Francisco Logueche|San Francisco Nuxaño|San Francisco Ozolotepec|San Francisco Sola|San Francisco Telixtlahuaca|San Francisco Teopan|San Francisco Tlapancingo|San Gabriel Mixtepec|San Ildefonso Amatlán|San Ildefonso Sola|San Ildefonso Villa Alta|San Jacinto Amilpas|San Jacinto Tlacotepec|San Jerónimo Coatlán|San Jerónimo Silacayoapilla|San Jerónimo Sosola|San Jerónimo Taviche|San Jerónimo Tecóatl|San Jorge Nuchita|San José Ayuquila|San José Chiltepec|San José del Peñasco|San José Estancia Grande|San José Independencia|San José Lachiguiri|San José Tenango|San Juan Achiutla|San Juan Atepec|Ánimas Trujano|San Juan Bautista Atatlahuca|San Juan Bautista Coixtlahuaca|San Juan Bautista Cuicatlán|San Juan Bautista Guelache|San Juan Bautista Jayacatlán|San Juan Bautista Lo de Soto|San Juan Bautista Suchitepec|San Juan Bautista Tlacoatzintepec|San Juan Bautista Tlachichilco|San Juan Bautista Tuxtepec|San Juan Cacahuatepec|San Juan Cieneguilla|San Juan Coatzóspam|San Juan Colorado|San Juan Comaltepec|San Juan Cotzocón|San Juan Chicomezúchil|San Juan Chilateca|San Juan del Estado|San Juan del Río|San Juan Diuxi|San Juan Evangelista Analco|San Juan Guelavía|San Juan Guichicovi|San Juan Ihualtepec|San Juan Juquila Mixes|San Juan Juquila Vijanos|San Juan Lachao|San Juan Lachigalla|San Juan Lajarcia|San Juan Lalana|San Juan de los Cués|San Juan Mazatlán|San Juan Mixtepec|San Juan Mixtepec|San Juan Ñumí|San Juan Ozolotepec|San Juan Petlapa|San Juan Quiahije|San Juan Quiotepec|San Juan Sayultepec|San Juan Tabaá|San Juan Tamazola|San Juan Teita|San Juan Teitipac|San Juan Tepeuxila|San Juan Teposcolula|San Juan Yaeé|San Juan Yatzona|San Juan Yucuita|San Lorenzo|San Lorenzo Albarradas|San Lorenzo Cacaotepec|San Lorenzo Cuaunecuiltitla|San Lorenzo Texmelúcan|San Lorenzo Victoria|San Lucas Camotlán|San Lucas Ojitlán|San Lucas Quiaviní|San Lucas Zoquiápam|San Luis Amatlán|San Marcial Ozolotepec|San Marcos Arteaga|Heroico San Martín de los Cansecos|San Martín Huamelúlpam|San Martín Itunyoso|San Martín Lachilá|San Martín Peras|San Martín Tilcajete|San Martín Toxpalan|San Martín Zacatepec|San Mateo Cajonos|Capulálpam de Méndez|San Mateo del Mar|San Mateo Yoloxochitlán|San Mateo Etlatongo|San Mateo Nejápam|San Mateo Peñasco|San Mateo Piñas|San Mateo Río Hondo|San Mateo Sindihui|San Mateo Tlapiltepec|San Melchor Betaza|San Miguel Achiutla|San Miguel Ahuehuetitlán|San Miguel Aloápam|San Miguel Amatitlán|San Miguel Amatlán|San Miguel Coatlán|San Miguel Chicahua|San Miguel Chimalapa|San Miguel del Puerto|San Miguel del Río|San Miguel Ejutla|San Miguel el Grande|San Miguel Huautla|San Miguel Mixtepec|San Miguel Panixtlahuaca|San Miguel Peras|San Miguel Piedras|San Miguel Quetzaltepec|San Miguel Santa Flor|Villa Sola de Vega|San Miguel Soyaltepec|San Miguel Suchixtepec|Villa Talea de Castro|San Miguel Tecomatlán|San Miguel Tenango|San Miguel Tequixtepec|San Miguel Tilquiápam|San Miguel Tlacamama|San Miguel Tlacotepec|San Miguel Tulancingo|San Miguel Yotao|San Nicolás|San Nicolás Hidalgo|San Pablo Coatlán|San Pablo Cuatro Venados|San Pablo Etla|San Pablo Huitzo|San Pablo Huixtepec|San Pablo Macuiltianguis|San Pablo Tijaltepec|San Pablo Villa de Mitla|San Pablo Yaganiza|San Pedro Amuzgos|San Pedro Apóstol|San Pedro Atoyac|San Pedro Cajonos|San Pedro Coxcaltepec Cántaros|San Pedro Comitancillo|San Pedro el Alto|San Pedro Huamelula|San Pedro Huilotepec|San Pedro Ixcatlán|San Pedro Ixtlahuaca|San Pedro Jaltepetongo|San Pedro Jicayán|San Pedro Jocotipac|San Pedro Juchatengo|San Pedro Mártir|San Pedro Mártir Quiechapa|San Pedro Mártir Yucuxaco|San Pedro Mixtepec|San Pedro Mixtepec|San Pedro Molinos|San Pedro Nopala|San Pedro Ocopetatillo|San Pedro Ocotepec|San Pedro Pochutla|San Pedro Quiatoni|San Pedro Sochiápam|San Pedro Tapanatepec|San Pedro Taviche|San Pedro Teozacoalco|San Pedro Teutila|San Pedro Tidaá|San Pedro Topiltepec|San Pedro Totolápam|Villa de Tututepec|San Pedro Yaneri|San Pedro Yólox|San Pedro y San Pablo Ayutla|Villa de Etla|San Pedro y San Pablo Teposcolula|San Pedro y San Pablo Tequixtepec|San Pedro Yucunama|San Raymundo Jalpan|San Sebastián Abasolo|San Sebastián Coatlán|San Sebastián Ixcapa|San Sebastián Nicananduta|San Sebastián Río Hondo|San Sebastián Tecomaxtlahuaca|San Sebastián Teitipac|San Sebastián Tutla|San Simón Almolongas|San Simón Zahuatlán|Santa Ana|Santa Ana Ateixtlahuaca|Santa Ana Cuauhtémoc|Santa Ana del Valle|Santa Ana Tavela|Santa Ana Tlapacoyan|Santa Ana Yareni|Santa Ana Zegache|Santa Catalina Quierí|Santa Catarina Cuixtla|Santa Catarina Ixtepeji|Santa Catarina Juquila|Santa Catarina Lachatao|Santa Catarina Loxicha|Santa Catarina Mechoacán|Santa Catarina Minas|Santa Catarina Quiané|Santa Catarina Tayata|Santa Catarina Ticuá|Santa Catarina Yosonotú|Santa Catarina Zapoquila|Santa Cruz Acatepec|Santa Cruz Amilpas|Santa Cruz de Bravo|Santa Cruz Itundujia|Santa Cruz Mixtepec|Santa Cruz Nundaco|Santa Cruz Papalutla|Santa Cruz Tacache de Mina|Santa Cruz Tacahua|Santa Cruz Tayata|Santa Cruz Xitla|Santa Cruz Xoxocotlán|Santa Cruz Zenzontepec|Santa Gertrudis|Santa Inés del Monte|Santa Inés Yatzeche|Santa Lucía del Camino|Santa Lucía Miahuatlán|Santa Lucía Monteverde|Santa Lucía Ocotlán|Santa María Alotepec|Santa María Apazco|Santa María la Asunción|Heroica Ciudad de Tlaxiaco|Ayoquezco de Aldama|Santa María Atzompa|Santa María Camotlán|Santa María Colotepec|Santa María Cortijo|Santa María Coyotepec|Santa María Chachoápam|Villa de Chilapa de Díaz|Santa María Chilchotla|Santa María Chimalapa|Santa María del Rosario|Santa María del Tule|Santa María Ecatepec|Santa María Guelacé|Santa María Guienagati|Santa María Huatulco|Santa María Huazolotitlán|Santa María Ipalapa|Santa María Ixcatlán|Santa María Jacatepec|Santa María Jalapa del Marqués|Santa María Jaltianguis|Santa María Lachixío|Santa María Mixtequilla|Santa María Nativitas|Santa María Nduayaco|Santa María Ozolotepec|Santa María Pápalo|Santa María Peñoles|Santa María Petapa|Santa María Quiegolani|Santa María Sola|Santa María Tataltepec|Santa María Tecomavaca|Santa María Temaxcalapa|Santa María Temaxcaltepec|Santa María Teopoxco|Santa María Tepantlali|Santa María Texcatitlán|Santa María Tlahuitoltepec|Santa María Tlalixtac|Santa María Tonameca|Santa María Totolapilla|Santa María Xadani|Santa María Yalina|Santa María Yavesía|Santa María Yolotepec|Santa María Yosoyúa|Santa María Yucuhiti|Santa María Zacatepec|Santa María Zaniza|Santa María Zoquitlán|Santiago Amoltepec|Santiago Apoala|Santiago Apóstol|Santiago Astata|Santiago Atitlán|Santiago Ayuquililla|Santiago Cacaloxtepec|Santiago Camotlán|Santiago Comaltepec|Villa de Santiago Chazumba|Santiago Choápam|Santiago del Río|Santiago Huajolotitlán|Santiago Huauclilla|Santiago Ihuitlán Plumas|Santiago Ixcuintepec|Santiago Ixtayutla|Santiago Jamiltepec|Santiago Jocotepec|Santiago Juxtlahuaca|Santiago Lachiguiri|Santiago Lalopa|Santiago Laollaga|Santiago Laxopa|Santiago Llano Grande|Santiago Matatlán|Santiago Miltepec|Santiago Minas|Santiago Nacaltepec|Santiago Nejapilla|Santiago Nundiche|Santiago Nuyoó|Santiago Pinotepa Nacional|Santiago Suchilquitongo|Santiago Tamazola|Santiago Tapextla|Villa Tejúpam de la Unión|Santiago Tenango|Santiago Tepetlapa|Santiago Tetepec|Santiago Texcalcingo|Santiago Textitlán|Santiago Tilantongo|Santiago Tillo|Santiago Tlazoyaltepec|Santiago Xanica|Santiago Xiacuí|Santiago Yaitepec|Santiago Yaveo|Santiago Yolomécatl|Santiago Yosondúa|Santiago Yucuyachi|Santiago Zacatepec|Santiago Zoochila|Nuevo Zoquiápam|Santo Domingo Ingenio|Santo Domingo Albarradas|Santo Domingo Armenta|Santo Domingo Chihuitán|Santo Domingo de Morelos|Santo Domingo Ixcatlán|Santo Domingo Nuxaá|Santo Domingo Ozolotepec|Santo Domingo Petapa|Santo Domingo Roayaga|Santo Domingo Tehuantepec|Santo Domingo Teojomulco|Santo Domingo Tepuxtepec|Santo Domingo Tlatayápam|Santo Domingo Tomaltepec|Santo Domingo Tonalá|Santo Domingo Tonaltepec|Santo Domingo Xagacía|Santo Domingo Yanhuitlán|Santo Domingo Yodohino|Santo Domingo Zanatepec|Santos Reyes Nopala|Santos Reyes Pápalo|Santos Reyes Tepejillo|Santos Reyes Yucuná|Santo Tomás Jalieza|Santo Tomás Mazaltepec|Santo Tomás Ocotepec|Santo Tomás Tamazulapan|San Vicente Coatlán|San Vicente Lachixío|San Vicente Nuñú|Silacayoápam|Sitio de Xitlapehua|Soledad Etla|Villa de Tamazulápam del Progreso|Tanetze de Zaragoza|Taniche|Tataltepec de Valdés|Teococuilco de Marcos Pérez|Teotitlán de Flores Magón|Teotitlán del Valle|Teotongo|Tepelmeme Villa de Morelos|Heroica Villa Tezoatlán de Segura y Luna, Cuna de la Independencia de Oaxaca|San Jerónimo Tlacochahuaya|Tlacolula de Matamoros|Tlacotepec Plumas|Tlalixtac de Cabrera|Totontepec Villa de Morelos|Trinidad Zaachila|La Trinidad Vista Hermosa|Unión Hidalgo|Valerio Trujano|San Juan Bautista Valle Nacional|Villa Díaz Ordaz|Yaxe|Magdalena Yodocono de Porfirio Díaz|Yogana|Yutanduchi de Guerrero|Villa de Zaachila|San Mateo Yucutindoo|Zapotitlán Lagunas|Zapotitlán Palmas|Santa Inés de Zaragoza|Zimatlán de Álvarez",
        "Puebla": "Acajete|Acateno|Acatlán|Acatzingo|Acteopan|Ahuacatlán|Ahuatlán|Ahuazotepec|Ahuehuetitla|Ajalpan|Albino Zertuche|Aljojuca|Altepexi|Amixtlán|Amozoc|Aquixtla|Atempan|Atexcal|Atlixco|Atoyatempan|Atzala|Atzitzihuacán|Atzitzintla|Axutla|Ayotoxco de Guerrero|Calpan|Caltepec|Camocuautla|Caxhuacan|Coatepec|Coatzingo|Cohetzala|Cohuecan|Coronango|Coxcatlán|Coyomeapan|Coyotepec|Cuapiaxtla de Madero|Cuautempan|Cuautinchán|Cuautlancingo|Cuayuca de Andrade|Cuetzalan del Progreso|Cuyoaco|Chalchicomula de Sesma|Chapulco|Chiautla|Chiautzingo|Chiconcuautla|Chichiquila|Chietla|Chigmecatitlán|Chignahuapan|Chignautla|Chila|Chila de la Sal|Honey|Chilchotla|Chinantla|Domingo Arenas|Eloxochitlán|Epatlán|Esperanza|Francisco Z. Mena|General Felipe Ángeles|Guadalupe|Guadalupe Victoria|Hermenegildo Galeana|Huaquechula|Huatlatlauca|Huauchinango|Huehuetla|Huehuetlán el Chico|Huejotzingo|Hueyapan|Hueytamalco|Hueytlalpan|Huitzilan de Serdán|Huitziltepec|Atlequizayan|Ixcamilpa de Guerrero|Ixcaquixtla|Ixtacamaxtitlán|Ixtepec|Izúcar de Matamoros|Jalpan|Jolalpan|Jonotla|Jopala|Juan C. Bonilla|Juan Galindo|Juan N. Méndez|Lafragua|Libres|La Magdalena Tlatlauquitepec|Mazapiltepec de Juárez|Mixtla|Molcaxac|Cañada Morelos|Naupan|Nauzontla|Nealtican|Nicolás Bravo|Nopalucan|Ocotepec|Ocoyucan|Olintla|Oriental|Pahuatlán|Palmar de Bravo|Pantepec|Petlalcingo|Piaxtla|Puebla|Quecholac|Quimixtlán|Rafael Lara Grajales|Los Reyes de Juárez|San Andrés Cholula|San Antonio Cañada|San Diego la Mesa Tochimiltzingo|San Felipe Teotlalcingo|San Felipe Tepatlán|San Gabriel Chilac|San Gregorio Atzompa|San Jerónimo Tecuanipan|San Jerónimo Xayacatlán|San José Chiapa|San José Miahuatlán|San Juan Atenco|San Juan Atzompa|San Martín Texmelucan|San Martín Totoltepec|San Matías Tlalancaleca|San Miguel Ixitlán|San Miguel Xoxtla|San Nicolás Buenos Aires|San Nicolás de los Ranchos|San Pablo Anicano|San Pedro Cholula|San Pedro Yeloixtlahuaca|San Salvador el Seco|San Salvador el Verde|San Salvador Huixcolotla|San Sebastián Tlacotepec|Santa Catarina Tlaltempan|Santa Inés Ahuatempan|Santa Isabel Cholula|Santiago Miahuatlán|Huehuetlán el Grande|Santo Tomás Hueyotlipan|Soltepec|Tecali de Herrera|Tecamachalco|Tecomatlán|Tehuacán|Tehuitzingo|Tenampulco|Teopantlán|Teotlalco|Tepanco de López|Tepango de Rodríguez|Tepatlaxco de Hidalgo|Tepeaca|Tepemaxalco|Tepeojuma|Tepetzintla|Tepexco|Tepexi de Rodríguez|Tepeyahualco|Tepeyahualco de Cuauhtémoc|Tetela de Ocampo|Teteles de Ávila Castillo|Teziutlán|Tianguismanalco|Tilapa|Tlacotepec de Benito Juárez|Tlacuilotepec|Tlachichuca|Tlahuapan|Tlaltenango|Tlanepantla|Tlaola|Tlapacoya|Tlapanalá|Tlatlauquitepec|Tlaxco|Tochimilco|Tochtepec|Totoltepec de Guerrero|Tulcingo|Tuzamapan de Galeana|Tzicatlacoyan|Venustiano Carranza|Vicente Guerrero|Xayacatlán de Bravo|Xicotepec|Xicotlán|Xiutetelco|Xochiapulco|Xochiltepec|Xochitlán de Vicente Suárez|Xochitlán Todos Santos|Yaonáhuac|Yehualtepec|Zacapala|Zacapoaxtla|Zacatlán|Zapotitlán|Zapotitlán de Méndez|Zaragoza|Zautla|Zihuateutla|Zinacatepec|Zongozotla|Zoquiapan|Zoquitlán",
        "Querétaro": "Amealco de Bonfil|Pinal de Amoles|Arroyo Seco|Cadereyta de Montes|Colón|Corregidora|Ezequiel Montes|Huimilpan|Jalpan de Serra|Landa de Matamoros|El Marqués|Pedro Escobedo|Peñamiller|Querétaro|San Joaquín|San Juan del Río|Tequisquiapan|Tolimán",
        "Quintana Roo": "Cozumel|Felipe Carrillo Puerto|Isla Mujeres|Othón P. Blanco|Benito Juárez|José María Morelos|Lázaro Cárdenas|Playa del Carmen|Tulum|Bacalar|Puerto Morelos",
        "San Luis Potosí": "Ahualulco del Sonido 13|Alaquines|Aquismón|Armadillo de los Infante|Cárdenas|Catorce|Cedral|Cerritos|Cerro de San Pedro|Ciudad del Maíz|Ciudad Fernández|Tancanhuitz|Ciudad Valles|Coxcatlán|Charcas|Ebano|Guadalcázar|Huehuetlán|Lagunillas|Matehuala|Mexquitic de Carmona|Moctezuma|Rayón|Rioverde|Salinas|San Antonio|San Ciro de Acosta|San Luis Potosí|San Martín Chalchicuautla|San Nicolás Tolentino|Santa Catarina|Santa María del Río|Santo Domingo|San Vicente Tancuayalab|Soledad de Graciano Sánchez|Tamasopo|Tamazunchale|Tampacán|Tampamolón Corona|Tamuín|Tanlajás|Tanquián de Escobedo|Tierra Nueva|Vanegas|Venado|Villa de Arriaga|Villa de Guadalupe|Villa de la Paz|Villa de Ramos|Villa de Reyes|Villa Hidalgo|Villa Juárez|Axtla de Terrazas|Xilitla|Zaragoza|Villa de Arista|Matlapa|El Naranjo|Villa de Pozos",
        "Sinaloa": "Ahome|Angostura|Badiraguato|Concordia|Cosalá|Culiacán|Choix|Elota|Escuinapa|El Fuerte|Guasave|Mazatlán|Mocorito|Rosario|Salvador Alvarado|San Ignacio|Sinaloa|Navolato|Eldorado|Juan José Ríos",
        "Sonora": "Aconchi|Agua Prieta|Álamos|Altar|Arivechi|Arizpe|Atil|Bacadéhuachi|Bacanora|Bacerac|Bacoachi|Bácum|Banámichi|Baviácora|Bavispe|Benjamín Hill|Caborca|Cajeme|Cananea|Carbó|La Colorada|Cucurpe|Cumpas|Divisaderos|Empalme|Etchojoa|Fronteras|Granados|Guaymas|Hermosillo|Huachinera|Huásabas|Huatabampo|Huépac|Imuris|Magdalena|Mazatán|Moctezuma|Naco|Nácori Chico|Nacozari de García|Navojoa|Nogales|Ónavas|Opodepe|Oquitoa|Pitiquito|Puerto Peñasco|Quiriego|Rayón|Rosario|Sahuaripa|San Felipe de Jesús|San Javier|San Luis Río Colorado|San Miguel de Horcasitas|San Pedro de la Cueva|Santa Ana|Santa Cruz|Sáric|Soyopa|Suaqui Grande|Tepache|Trincheras|Tubutama|Ures|Villa Hidalgo|Villa Pesqueira|Yécora|General Plutarco Elías Calles|Benito Juárez|San Ignacio Río Muerto",
        "Tabasco": "Balancán|Cárdenas|Centla|Centro|Comalcalco|Cunduacán|Emiliano Zapata|Huimanguillo|Jalapa|Jalpa de Méndez|Jonuta|Macuspana|Nacajuca|Paraíso|Tacotalpa|Teapa|Tenosique",
        "Tamaulipas": "Abasolo|Aldama|Altamira|Antiguo Morelos|Burgos|Bustamante|Camargo|Casas|Ciudad Madero|Cruillas|Gómez Farías|González|Güémez|Guerrero|Gustavo Díaz Ordaz|Hidalgo|Jaumave|Jiménez|Llera|Mainero|El Mante|Matamoros|Méndez|Mier|Miguel Alemán|Miquihuana|Nuevo Laredo|Nuevo Morelos|Ocampo|Padilla|Palmillas|Reynosa|Río Bravo|San Carlos|San Fernando|San Nicolás|Soto la Marina|Tampico|Tula|Valle Hermoso|Victoria|Villagrán|Xicoténcatl",
        "Tlaxcala": "Amaxac de Guerrero|Apetatitlán de Antonio Carvajal|Atlangatepec|Atltzayanca|Apizaco|Calpulalpan|El Carmen Tequexquitla|Cuapiaxtla|Cuaxomulco|Chiautempan|Muñoz de Domingo Arenas|Españita|Huamantla|Hueyotlipan|Ixtacuixtla de Mariano Matamoros|Ixtenco|Mazatecochco de José María Morelos|Contla de Juan Cuamatzi|Tepetitla de Lardizábal|Sanctórum de Lázaro Cárdenas|Nanacamilpa de Mariano Arista|Acuamanala de Miguel Hidalgo|Natívitas|Panotla|San Pablo del Monte|Santa Cruz Tlaxcala|Tenancingo|Teolocholco|Tepeyanco|Terrenate|Tetla de la Solidaridad|Tetlatlahuca|Tlaxcala|Tlaxco|Tocatlán|Totolac|Ziltlaltépec de Trinidad Sánchez Santos|Tzompantepec|Xaloztoc|Xaltocan|Papalotla de Xicohténcatl|Xicohtzinco|Yauhquemehcan|Zacatelco|Benito Juárez|Emiliano Zapata|Lázaro Cárdenas|La Magdalena Tlaltelulco|San Damián Texóloc|San Francisco Tetlanohcan|San Jerónimo Zacualpan|San José Teacalco|San Juan Huactzinco|San Lorenzo Axocomanitla|San Lucas Tecopilco|Santa Ana Nopalucan|Santa Apolonia Teacalco|Santa Catarina Ayometla|Santa Cruz Quilehtla|Santa Isabel Xiloxoxtla",
        "Veracruz": "Acajete|Acatlán|Acayucan|Actopan|Acula|Acultzingo|Camarón de Tejeda|Alpatláhuac|Alto Lucero de Gutiérrez Barrios|Altotonga|Alvarado|Amatitlán|Naranjos Amatlán|Amatlán de los Reyes|Angel R. Cabada|La Antigua|Apazapan|Aquila|Astacinga|Atlahuilco|Atoyac|Atzacan|Atzalan|Tlaltetela|Ayahualulco|Banderilla|Benito Juárez|Boca del Río|Calcahualco|Camerino Z. Mendoza|Carrillo Puerto|Catemaco|Cazones de Herrera|Cerro Azul|Citlaltépetl|Coacoatzintla|Coahuitlán|Coatepec|Coatzacoalcos|Coatzintla|Coetzala|Colipa|Comapa|Córdoba|Cosamaloapan de Carpio|Cosautlán de Carvajal|Coscomatepec|Cosoleacaque|Cotaxtla|Coxquihui|Coyutla|Cuichapa|Cuitláhuac|Chacaltianguis|Chalma|Chiconamel|Chiconquiaco|Chicontepec|Chinameca|Chinampa de Gorostiza|Las Choapas|Chocamán|Chontla|Chumatlán|Emiliano Zapata|Espinal|Filomeno Mata|Fortín|Gutiérrez Zamora|Hidalgotitlán|Huatusco|Huayacocotla|Hueyapan de Ocampo|Huiloapan de Cuauhtémoc|Ignacio de la Llave|Ilamatlán|Isla|Ixcatepec|Ixhuacán de los Reyes|Ixhuatlán del Café|Ixhuatlancillo|Ixhuatlán del Sureste|Ixhuatlán de Madero|Ixmatlahuacan|Ixtaczoquitlán|Jalacingo|Xalapa|Jalcomulco|Jáltipan|Jamapa|Jesús Carranza|Xico|Jilotepec|Juan Rodríguez Clara|Juchique de Ferrer|Landero y Coss|Lerdo de Tejada|Magdalena|Maltrata|Manlio Fabio Altamirano|Mariano Escobedo|Martínez de la Torre|Mecatlán|Mecayapan|Medellín de Bravo|Miahuatlán|Las Minas|Minatitlán|Misantla|Mixtla de Altamirano|Moloacán|Naolinco|Naranjal|Nautla|Nogales|Oluta|Omealca|Orizaba|Otatitlán|Oteapan|Ozuluama de Mascareñas|Pajapan|Pánuco|Papantla|Paso del Macho|Paso de Ovejas|La Perla|Perote|Platón Sánchez|Playa Vicente|Poza Rica de Hidalgo|Las Vigas de Ramírez|Pueblo Viejo|Puente Nacional|Rafael Delgado|Rafael Lucio|Los Reyes|Río Blanco|Saltabarranca|San Andrés Tenejapan|San Andrés Tuxtla|San Juan Evangelista|Santiago Tuxtla|Sayula de Alemán|Soconusco|Sochiapa|Soledad Atzompa|Soledad de Doblado|Soteapan|Tamalín|Tamiahua|Tampico Alto|Tancoco|Tantima|Tantoyuca|Tatatila|Castillo de Teayo|Tecolutla|Tehuipango|Álamo Temapache|Tempoal|Tenampa|Tenochtitlán|Teocelo|Tepatlaxco|Tepetlán|Tepetzintla|Tequila|José Azueta|Texcatepec|Texhuacán|Texistepec|Tezonapa|Tierra Blanca|Tihuatlán|Tlacojalpan|Tlacolulan|Tlacotalpan|Tlacotepec de Mejía|Tlachichilco|Tlalixcoyan|Tlalnelhuayocan|Tlapacoyan|Tlaquilpa|Tlilapan|Tomatlán|Tonayán|Totutla|Tuxpan|Tuxtilla|Ursulo Galván|Vega de Alatorre|Veracruz|Villa Aldama|Xoxocotla|Yanga|Yecuatla|Zacualpan|Zaragoza|Zentla|Zongolica|Zontecomatlán de López y Fuentes|Zozocolco de Hidalgo|Agua Dulce|El Higo|Nanchital de Lázaro Cárdenas del Río|Tres Valles|Carlos A. Carrillo|Tatahuicapan de Juárez|Uxpanapa|San Rafael|Santiago Sochiapan",
        "Yucatán": "Abalá|Acanceh|Akil|Baca|Bokobá|Buctzotz|Cacalchén|Calotmul|Cansahcab|Cantamayec|Celestún|Cenotillo|Conkal|Cuncunul|Cuzamá|Chacsinkín|Chankom|Chapab|Chemax|Chicxulub Pueblo|Chichimilá|Chikindzonot|Chocholá|Chumayel|Dzan|Dzemul|Dzidzantún|Dzilam de Bravo|Dzilam González|Dzitás|Dzoncauich|Espita|Halachó|Hocabá|Hoctún|Homún|Huhí|Hunucmá|Ixil|Izamal|Kanasín|Kantunil|Kaua|Kinchil|Kopomá|Mama|Maní|Maxcanú|Mayapán|Mérida|Mocochá|Motul|Muna|Muxupip|Opichén|Oxkutzcab|Panabá|Peto|Progreso|Quintana Roo|Río Lagartos|Sacalum|Samahil|Sanahcat|San Felipe|Santa Elena|Seyé|Sinanché|Sotuta|Sucilá|Sudzal|Suma|Tahdziú|Tahmek|Teabo|Tecoh|Tekal de Venegas|Tekantó|Tekax|Tekit|Tekom|Telchac Pueblo|Telchac Puerto|Temax|Temozón|Tepakán|Tetiz|Teya|Ticul|Timucuy|Tinum|Tixcacalcupul|Tixkokob|Tixméhuac|Tixpéual|Tizimín|Tunkás|Tzucacab|Uayma|Ucú|Umán|Valladolid|Xocchel|Yaxcabá|Yaxkukul|Yobaín",
        "Zacatecas": "Apozol|Apulco|Atolinga|Benito Juárez|Calera|Cañitas de Felipe Pescador|Concepción del Oro|Cuauhtémoc|Chalchihuites|Fresnillo|Trinidad García de la Cadena|Genaro Codina|General Enrique Estrada|General Francisco R. Murguía|El Plateado de Joaquín Amaro|General Pánfilo Natera|Guadalupe|Huanusco|Jalpa|Jerez|Jiménez del Teul|Juan Aldama|Juchipila|Loreto|Luis Moya|Mazapil|Melchor Ocampo|Mezquital del Oro|Miguel Auza|Momax|Monte Escobedo|Morelos|Moyahua de Estrada|Nochistlán de Mejía|Noria de Ángeles|Ojocaliente|Pánuco|Pinos|Río Grande|Sain Alto|El Salvador|Sombrerete|Susticacán|Tabasco|Tepechitlán|Tepetongo|Teúl de González Ortega|Tlaltenango de Sánchez Román|Valparaíso|Vetagrande|Villa de Cos|Villa García|Villa González Ortega|Villa Hidalgo|Villanueva|Zacatecas|Trancoso|Santa María de la Paz",
    ]

    static func names(in state: String) -> [String] {
        (entries[state] ?? "").split(separator: "|").map(String.init)
    }
}

private struct MapLocationPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var latitude: Double?
    @Binding var longitude: Double?
    var searchRegion = ""
    var municipality = ""
    var onConfirm: (() -> Void)? = nil

    @State private var draftCoordinate: CLLocationCoordinate2D?
    @State private var cameraPosition = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
            span: MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10)
        )
    )

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $cameraPosition) {
                    if let draftCoordinate {
                        Marker("Ubicación del aporte", coordinate: draftCoordinate)
                            .tint(AppColors.chile)
                    }
                }
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .simultaneousGesture(SpatialTapGesture().onEnded { value in
                    guard let coordinate = proxy.convert(value.location, from: .local) else { return }
                    draftCoordinate = coordinate
                })
                .safeAreaInset(edge: .bottom) {
                    Text("Toca el mapa para colocar el marcador. Puedes mover el mapa para acercarte.")
                        .font(.footnote)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(.regularMaterial)
                }
            }
            .navigationTitle("Ubicación")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        guard let draftCoordinate else { return }
                        latitude = draftCoordinate.latitude
                        longitude = draftCoordinate.longitude
                        onConfirm?()
                        dismiss()
                    }
                    .disabled(draftCoordinate == nil)
                }
            }
            .task {
                if let latitude, let longitude {
                    let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                    draftCoordinate = coordinate
                    center(on: coordinate)
                } else if !searchRegion.isEmpty {
                    let query = [municipality, searchRegion, "México"].filter { !$0.isEmpty }.joined(separator: ", ")
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = query
                    request.resultTypes = .address
                    if let response = try? await MKLocalSearch(request: request).start(),
                       draftCoordinate == nil,
                       let item = response.mapItems.first(where: {
                           MexicanStates.state(in: $0.placemark.administrativeArea ?? "") == searchRegion
                       }) {
                        center(on: item.placemark.coordinate)
                    }
                }
            }
        }
    }

    private func center(on coordinate: CLLocationCoordinate2D) {
        cameraPosition = .region(MKCoordinateRegion(center: coordinate,
                                                     span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)))
    }
}
