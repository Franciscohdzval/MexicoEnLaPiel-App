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
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("TU HISTORIA, EN IMÁGENES")
                            .font(.caption.weight(.bold))
                            .tracking(1.7)
                            .foregroundStyle(AppColors.oro)
                        Text("Comparte algo\nque merece quedarse.")
                            .font(.system(size: 32, weight: .semibold))
                            .tracking(-0.7)
                            .foregroundStyle(AppColors.tinta)
                        Text("Una receta, bebida o lugar de México.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 12)

                    photoSection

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
                            Divider().padding(.leading, 16)
                            TextField("Nombre de la publicación", text: $title)
                                .textInputAutocapitalization(.words)
                                .padding(16)
                            Divider().padding(.leading, 16)
                            TextField("Tu nombre o seudónimo", text: $authorName)
                                .textInputAutocapitalization(.words)
                                .padding(16)
                        }
                        .background(.white, in: RoundedRectangle(cornerRadius: 22))
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeading("De dónde viene", eyebrow: "02")
                        VStack(spacing: 0) {
                            TextField("Estado", text: $region)
                                .textInputAutocapitalization(.words)
                                .padding(16)
                            Divider().padding(.leading, 16)
                            TextField("Municipio o comunidad", text: $municipality)
                                .textInputAutocapitalization(.words)
                                .padding(16)
                            Divider().padding(.leading, 16)
                            Button { showingMapPicker = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "map")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(AppColors.chile)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(latitude == nil ? "Añadir al mapa" : "Ubicación marcada")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(AppColors.tinta)
                                        Text(kind == .place ? "Obligatorio para lugares" : "Opcional · descubre su región")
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
                                Text("Marca el lugar para que la comunidad pueda encontrarlo.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 14)
                            }
                        }
                        .background(.white, in: RoundedRectangle(cornerRadius: 22))
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeading("La historia", eyebrow: "03")
                        TextEditor(text: $details)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 140)
                            .padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 22))
                            .overlay(alignment: .topLeading) {
                                if details.isEmpty {
                                    Text("Ingredientes, preparación o qué hace especial este lugar…")
                                        .font(.body)
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 17)
                                        .padding(.vertical, 20)
                                        .allowsHitTesting(false)
                                }
                            }
                    }

                    Label("Tus aportes se guardan en este dispositivo en esta versión.", systemImage: "lock.shield")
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
                LinearGradient(colors: [AppColors.crema, Color.white], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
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
                    .fontWeight(.semibold)
                    .foregroundStyle(canSave ? AppColors.verde : .secondary)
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
        .background(.white, in: RoundedRectangle(cornerRadius: 26))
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
