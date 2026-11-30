import Foundation
import CoreLocation

/// Gets a one-time location fix and a readable place name for it.
@MainActor
final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    @Published var placeName: String?
    @Published var status: CLAuthorizationStatus
    @Published var errorMessage: String?

    private let manager = CLLocationManager()

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    var isDenied: Bool { status == .denied || status == .restricted }

    func requestLocation() {
        errorMessage = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            errorMessage = "Location is off for Poop Map. Turn it on in Settings → Poop Map → Location."
        default:
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.status = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.location = latest
            await self.lookUpPlaceName(for: latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.errorMessage = "Couldn't find your location. Try again."
        }
    }

    private func lookUpPlaceName(for location: CLLocation) async {
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return }
        // e.g. "Golden Gate Park, San Francisco" or "123 Main St, Oakland"
        let parts = [placemark.name, placemark.locality].compactMap { $0 }
        placeName = parts.isEmpty ? nil : Array(NSOrderedSet(array: parts)).compactMap { $0 as? String }.joined(separator: ", ")
    }
}
