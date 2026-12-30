import MapKit
import PhotosUI
import SwiftUI
import UIKit

struct ContributionForm: View {
    @Environment(\.dismiss) private var dismiss

    @State private var kind: ContributionKind = .recipe
    @State private var title = ""
    @State private var authorName = ""
    @State private var region = ""
    @State private var municipality = ""
    @State private var details = ""
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var showingMapPicker = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var isConvertingPhoto = false
    @State private var photoError: String?

    let onSave: (CommunityContribution) -> Void

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        photoData != nil && !isConvertingPhoto &&
        (kind != .place || (latitude != nil && longitude != nil))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("¿Qué quieres compartir?") {
                    Picker("Categoría", selection: $kind) {
                        ForEach(ContributionKind.allCases) { option in
                            Label(option.title, systemImage: option.symbol)
                                .tag(option)
                        }
                    }
                    TextField("Nombre", text: $title)
                        .textInputAutocapitalization(.words)
                    TextField("Tu nombre o seudónimo", text: $authorName)
                        .textInputAutocapitalization(.words)
                }

                Section("Foto obligatoria") {
                    PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                        Label(photoData == nil ? "Agregar una foto" : "Cambiar la foto", systemImage: "photo.badge.plus")
                            .font(.body.weight(.semibold))
                    }
                    if let photoData, let image = UIImage(data: photoData) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 190)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        Text("Lista para publicar · JPEG optimizado")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if isConvertingPhoto {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Preparando la foto…")
                                .font(.subheadline)
                        }
                    } else {
                        Text("Agrega una foto para publicar. Se redimensionará y convertirá automáticamente a JPEG.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let photoError {
                        Text(photoError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("Origen") {
                    TextField("Estado", text: $region)
                        .textInputAutocapitalization(.words)
                    TextField("Municipio o comunidad", text: $municipality)
                        .textInputAutocapitalization(.words)
                    Button {
                        showingMapPicker = true
                    } label: {
                        Label(
                            latitude == nil ? "Marcar en el mapa" : "Cambiar ubicación",
                            systemImage: "mappin.and.ellipse"
                        )
                    }
                    if latitude != nil {
                        Label("Ubicación marcada", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(AppColors.verde)
                    }
                    if kind == .place && latitude == nil {
                        Text("Marca el lugar en el mapa para que otras personas puedan encontrarlo.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("La historia") {
                    TextField("Ingredientes y preparación, o qué hace especial este lugar o bebida", text: $details, axis: .vertical)
                        .lineLimit(5...10)
                }

                Section {
                    Text("Este prototipo guarda tus aportes en este dispositivo. El contenido todavía no se comparte con otros usuarios.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppColors.crema)
            .tint(AppColors.chile)
            .navigationTitle("Comparte cultura")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Publicar") {
                        let contribution = CommunityContribution(
                            kind: kind,
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                            region: region.trimmingCharacters(in: .whitespacesAndNewlines),
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines),
                            municipality: municipality.trimmingCharacters(in: .whitespacesAndNewlines),
                            authorName: authorName.trimmingCharacters(in: .whitespacesAndNewlines),
                            latitude: latitude,
                            longitude: longitude,
                            photoData: photoData
                        )
                        onSave(contribution)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingMapPicker) {
                MapLocationPicker(latitude: $latitude, longitude: $longitude)
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await preparePhoto(item) }
            }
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
