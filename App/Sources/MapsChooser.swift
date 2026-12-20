import SwiftUI
import MapKit
import TravelKit

enum MapsApp {
    case apple, google
}

/// Opens directions (from where you are, through the stops in order, by car) or one place in Apple Maps or Google Maps.
enum MapsOpener {
    static func directions(to stops: [MapStop], in app: MapsApp) {
        guard let last = stops.last else { return }
        switch app {
        case .apple:
            let coords = stops.compactMap { s in s.lat.flatMap { lat in s.lng.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } } }
            if coords.count == stops.count {
                let items = zip(stops, coords).map { s, c -> MKMapItem in
                    let m = MKMapItem(placemark: MKPlacemark(coordinate: c))
                    m.name = s.name
                    return m
                }
                MKMapItem.openMaps(with: items, launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            } else if let url = MapLinks.appleDirections(last) {
                UIApplication.shared.open(url)
            }
        case .google:
            if let url = MapLinks.googleDirections(stops) { openGoogle(url) }
        }
    }

    static func place(_ stop: MapStop, in app: MapsApp) {
        switch app {
        case .apple: if let url = MapLinks.applePlace(stop) { UIApplication.shared.open(url) }
        case .google: if let url = MapLinks.googlePlace(stop) { openGoogle(url) }
        }
    }

    /// The Google Maps app when it's installed, else Google Maps in Safari.
    static func openGoogle(_ url: URL) {
        guard let app = MapLinks.googleApp(url) else { UIApplication.shared.open(url); return }
        UIApplication.shared.open(app) { opened in
            if !opened { UIApplication.shared.open(url) }
        }
    }
}

extension View {
    /// Asks which maps app to open: Apple Maps or Google Maps.
    func mapsChooser(_ title: String, isPresented: Binding<Bool>, pick: @escaping (MapsApp) -> Void) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button("Open in Apple Maps") { pick(.apple) }
                .accessibilityIdentifier("openInAppleMaps")
            Button("Open in Google Maps") { pick(.google) }
                .accessibilityIdentifier("openInGoogleMaps")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("mapsCancel")
        }
    }
}
