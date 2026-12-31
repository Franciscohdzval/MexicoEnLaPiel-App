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
        hasValidScope && !isCheckingModeration &&
        ContributionModeration.textIssue(in: [title, defaultAuthorName, region, municipality, details, kind == .place ? "" : preparation]) == nil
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

                    ModerationNotice(fields: [title, defaultAuthorName, region, municipality, details, kind == .place ? "" : preparation])

                    Label("Revisamos el texto y la foto antes de publicar. Tus aportes se guardan en este dispositivo.", systemImage: "lock.shield")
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
        if let issue = ContributionModeration.textIssue(in: [title, defaultAuthorName, region, municipality, details, kind == .place ? "" : preparation]) {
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
    @State private var matches: [MKMapItem] = []
    @State private var searching = false
    @State private var searchFailed = false

    let onSave: (CulturalPlace) -> Void

    private var canSave: Bool {
        latitude != nil && longitude != nil && !region.isEmpty &&
        !municipality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Ubicación") {
                    Picker("Estado", selection: $region) {
                        Text("Selecciona un estado").tag("")
                        ForEach(MexicanStates.names, id: \.self) { state in
                            Text(state).tag(state)
                        }
                    }
                    TextField("Municipio o comunidad", text: $municipality)
                        .textInputAutocapitalization(.words)
                    if searching { ProgressView("Buscando ubicación…") }
                    ForEach(Array(matches.enumerated()), id: \.offset) { _, item in
                        Button {
                            latitude = item.placemark.coordinate.latitude
                            longitude = item.placemark.coordinate.longitude
                            matches = []
                        } label: {
                            Label(item.name ?? municipality, systemImage: "mappin.and.ellipse")
                        }
                    }
                    if searchFailed {
                        Text("No se encontró el sitio. Puedes marcarlo en el mapa.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button { showingMapPicker = true } label: {
                        Label(latitude == nil ? "Marcar punto en el mapa" : "Punto marcado", systemImage: latitude == nil ? "mappin.and.ellipse" : "checkmark.circle.fill")
                    }
                } footer: {
                    Text("Selecciona un resultado o marca el punto en el mapa para ubicar la experiencia.")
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
                            municipality: municipality.trimmingCharacters(in: .whitespacesAndNewlines),
                            region: region.trimmingCharacters(in: .whitespacesAndNewlines),
                            latitude: latitude ?? 0,
                            longitude: longitude ?? 0
                        )
                        onSave(location)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingMapPicker) {
                MapLocationPicker(latitude: $latitude, longitude: $longitude)
            }
            .onChange(of: region) { _, _ in
                latitude = nil
                longitude = nil
            }
            .onChange(of: municipality) { _, _ in
                latitude = nil
                longitude = nil
            }
            .task(id: region + "|" + municipality) {
                matches = []
                searching = false
                searchFailed = false
                let query = municipality.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !region.isEmpty, query.count >= 2 else { return }
                do {
                    try await Task.sleep(nanoseconds: 300_000_000)
                    try Task.checkCancellation()
                    searching = true
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = "\(query), \(region), México"
                    request.resultTypes = .address
                    let response = try await MKLocalSearch(request: request).start()
                    try Task.checkCancellation()
                    matches = Array(response.mapItems.filter {
                        $0.placemark.countryCode == "MX" &&
                        MexicanStates.state(in: $0.placemark.administrativeArea ?? "") == region
                    }.prefix(5))
                    searchFailed = matches.isEmpty
                } catch {
                    if !Task.isCancelled { searchFailed = true }
                }
                if !Task.isCancelled { searching = false }
            }
        }
        .tint(AppColors.verde)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct MapLocationPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var latitude: Double?
    @Binding var longitude: Double?

    @State private var cameraPosition = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 23.6345, longitude: -102.5528),
            span: MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10)
        )
    )

    private var selectedCoordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $cameraPosition) {
                    if let selectedCoordinate {
                        Marker("Ubicación del aporte", coordinate: selectedCoordinate)
                            .tint(AppColors.chile)
                    }
                }
                .mapControls {
                    MapCompass()
                    MapScaleView()
                }
                .onTapGesture { point in
                    guard let coordinate = proxy.convert(point, from: .local) else { return }
                    latitude = coordinate.latitude
                    longitude = coordinate.longitude
                }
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
                    Button("Listo") { dismiss() }
                        .disabled(selectedCoordinate == nil)
                }
            }
        }
    }
}
