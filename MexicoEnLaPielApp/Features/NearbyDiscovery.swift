import SwiftUI
import MapKit
import CoreLocation
import UIKit

@MainActor
final class NearbyLocationService: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    enum Status: Equatable { case idle, requesting, locating, ready, denied, failed }
    @Published private(set) var status: Status = .idle
    @Published private(set) var location: CLLocation?
    @Published private(set) var message = ""
    @Published private(set) var locality = ""
    private let geocoder = CLGeocoder()
    private let manager = CLLocationManager()
    private var requested = false
    private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request() {
        requested = true
        switch manager.authorizationStatus {
        case .notDetermined:
            status = .requesting
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            locate()
        case .denied, .restricted:
            status = .denied
            message = "Activa la ubicación para México en la configuración de iOS."
        @unknown default:
            status = .failed
            message = "No se pudo acceder a tu ubicación."
        }
    }

    func stop() {
        requested = false
        timeout?.cancel()
        manager.stopUpdatingLocation()
        location = nil
        locality = ""
        geocoder.cancelGeocode()
        status = .idle
    }

    private func locate() {
        status = .locating
        manager.requestLocation()
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled, let self, self.status == .locating else { return }
            self.status = .failed
            self.message = "No se pudo obtener tu ubicación. Revisa la señal e inténtalo de nuevo."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard requested else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if status == .requesting || status == .denied { locate() }
        case .denied, .restricted:
            timeout?.cancel()
            location = nil
            status = .denied
            message = "Activa la ubicación para México en la configuración de iOS."
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard requested, let latest = locations.last, latest.horizontalAccuracy >= 0,
              abs(latest.timestamp.timeIntervalSinceNow) < 300 else { return }
        timeout?.cancel()
        location = latest
        status = .ready
        geocoder.cancelGeocode()
        Task { [weak self] in
            guard let self,
                  let placemark = try? await self.geocoder.reverseGeocodeLocation(latest).first,
                  self.requested, self.location?.timestamp == latest.timestamp else { return }
            self.locality = [placemark.locality, placemark.administrativeArea]
                .compactMap { $0 }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                .joined(separator: ", ")
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard requested else { return }
        timeout?.cancel()
        status = .failed
        message = "No se pudo obtener tu ubicación. Inténtalo de nuevo."
    }
}

enum NearbyOrder: String, CaseIterable {
    case likes = "Me gusta"
    case stars = "Mi nota"
    case distance = "Distancia"
}


// MapKit listings are venues, not community posts. They have no app likes or ratings.
struct NearbyVenue: Identifiable {
    let item: MKMapItem
    let kind: ContributionKind
    let distance: CLLocationDistance
    var coordinate: CLLocationCoordinate2D { item.placemark.coordinate }
    var name: String { item.name ?? "Lugar cercano" }
    var id: String {
        "\(name.lowercased())|\(String(format: "%.4f", coordinate.latitude))|\(String(format: "%.4f", coordinate.longitude))"
    }
}

struct NearbySearchResult {
    let venues: [NearbyVenue]
    let failed: Bool
}

enum NearbyVenueSearch {
    static func search(around location: CLLocation, radius: Double, kind: ContributionKind?) async -> NearbySearchResult {
        let kinds = kind.map { [$0] } ?? ContributionKind.allCases
        let span = max(0.1, radius * 2 / 85)
        let region = MKCoordinateRegion(center: location.coordinate,
                                        span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
        var found: [NearbyVenue] = []
        var seen = Set<String>()
        var successfulRequests = 0
        for category in kinds {
            guard !Task.isCancelled else { break }
            let request = MKLocalSearch.Request()
            request.region = region
            request.resultTypes = .pointOfInterest
            switch category {
            case .place:
                request.naturalLanguageQuery = "atracciones turísticas"
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.museum, .nationalPark, .park, .zoo, .aquarium])
            case .recipe:
                request.naturalLanguageQuery = "restaurantes mexicanos"
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant])
            case .drink:
                request.naturalLanguageQuery = "cafeterías y bares"
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.cafe, .brewery, .winery, .nightlife])
            }
            guard let response = try? await MKLocalSearch(request: request).start(), !Task.isCancelled else { continue }
            successfulRequests += 1
            for item in response.mapItems {
                let coordinate = item.placemark.coordinate
                guard CLLocationCoordinate2DIsValid(coordinate), item.name != nil else { continue }
                let distance = location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
                guard distance <= radius * 1000 else { continue }
                let venue = NearbyVenue(item: item, kind: category, distance: distance)
                if seen.insert(venue.id).inserted { found.append(venue) }
            }
        }
        return NearbySearchResult(venues: found.sorted { $0.distance < $1.distance }, failed: successfulRequests == 0)
    }
}

func nearbyDistanceLabel(_ distance: CLLocationDistance) -> String {
    distance < 1000 ? "\(Int(distance.rounded())) m" : String(format: "%.1f km", distance / 1000)
}

// Stepped lines reference the stone fretwork of Mitla.
struct NearbyFretwork: View {
    var body: some View {
        Canvas { context, size in
            for row in 0..<7 {
                let y = CGFloat(row) * 13 + 5
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                for step in 0..<6 {
                    let x = CGFloat(step) * 23
                    path.addLine(to: CGPoint(x: x + 7, y: y))
                    path.addLine(to: CGPoint(x: x + 7, y: y - 6))
                    path.addLine(to: CGPoint(x: x + 17, y: y - 6))
                    path.addLine(to: CGPoint(x: x + 17, y: y))
                    path.addLine(to: CGPoint(x: x + 23, y: y))
                }
                context.stroke(path, with: .color(AppColors.oro.opacity(0.22)), lineWidth: 1)
            }
        }
        .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct NearbyVenueCard: View {
    let venue: NearbyVenue
    var body: some View {
        HStack(spacing: 12) {
            CulturalCategoryIcon(kind: venue.kind, size: 23)
                .foregroundStyle(venue.kind.accentColor)
                .frame(width: 48, height: 48)
                .background(venue.kind.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 4) {
                Text(venue.name).font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.tinta).lineLimit(2)
                Text("\(venue.kind == .recipe ? "Restaurante" : venue.kind == .drink ? "Café o bar" : "Atracción") · \(nearbyDistanceLabel(venue.distance))")
                    .font(.caption).foregroundStyle(AppColors.tinta.opacity(0.62))
                Text("Apple Maps").font(.caption2.weight(.medium)).foregroundStyle(AppColors.oro)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(11)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }
}

struct NearbyVenueDetail: View {
    @Environment(\.dismiss) private var dismiss
    let venue: NearbyVenue
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                CulturalCategoryIcon(kind: venue.kind, size: 32)
                    .foregroundStyle(venue.kind.accentColor)
                Text(venue.name).font(.system(size: 32, weight: .semibold, design: .rounded))
                Text(venue.item.placemark.title ?? "").font(.subheadline).foregroundStyle(.secondary)
                Label(nearbyDistanceLabel(venue.distance), systemImage: "location")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.verde)
                Text("Información de Apple Maps. Este lugar todavía no tiene valoraciones de la comunidad en la app.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    venue.item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                } label: {
                    Label("Cómo llegar", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(15)
                        .background(AppColors.verde, in: RoundedRectangle(cornerRadius: 17))
                        .foregroundStyle(AppColors.crema)
                }
                Spacer()
            }
            .padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background { PremiumPageBackground() }
            .navigationTitle("Lugar cercano").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
