import SwiftUI
import GoogleMaps

/// One emoji pin on the map.
struct MapPin: Identifiable, Equatable {
    let id: UUID
    let coordinate: CLLocationCoordinate2D
    let emoji: String
    let title: String
    let isMine: Bool
    /// When set, the pin shows this photo in a bubble instead of the emoji.
    var photoURL: URL? = nil
    /// How many poops are stacked at this spot.
    var count: Int = 1

    static func == (lhs: MapPin, rhs: MapPin) -> Bool {
        lhs.id == rhs.id && lhs.emoji == rhs.emoji && lhs.isMine == rhs.isMine
            && lhs.photoURL == rhs.photoURL && lhs.count == rhs.count
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }
}

/// Where the map should look.
struct MapCamera: Equatable {
    var latitude: Double
    var longitude: Double
    var zoom: Float

    /// Most of the Bay Area: SF, Oakland, and down to San Jose.
    static let bayArea = MapCamera(latitude: 37.6, longitude: -122.2, zoom: 9)
}

/// Google Maps for SwiftUI, with emoji pins you can tap.
struct GoogleMapView: UIViewRepresentable {
    var pins: [MapPin]
    var camera: MapCamera
    var showsMyLocation = true
    var isInteractive = true
    var onTapPin: ((UUID) -> Void)?

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        options.camera = GMSCameraPosition(
            latitude: camera.latitude, longitude: camera.longitude, zoom: camera.zoom
        )
        let mapView = GMSMapView(options: options)
        mapView.delegate = context.coordinator
        mapView.isMyLocationEnabled = showsMyLocation
        mapView.settings.myLocationButton = showsMyLocation && isInteractive
        mapView.settings.compassButton = isInteractive
        mapView.settings.setAllGesturesEnabled(isInteractive)
        context.coordinator.lastCamera = camera
        context.coordinator.sync(pins: pins, on: mapView)
        return mapView
    }

    func updateUIView(_ mapView: GMSMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(pins: pins, on: mapView)

        // Only move the camera when the caller asks for a new spot,
        // so redraws don't yank the map away from where you scrolled.
        if context.coordinator.lastCamera != camera {
            context.coordinator.lastCamera = camera
            mapView.animate(to: GMSCameraPosition(
                latitude: camera.latitude, longitude: camera.longitude, zoom: camera.zoom
            ))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, GMSMapViewDelegate {
        var parent: GoogleMapView
        var lastCamera: MapCamera?
        private var markers: [UUID: GMSMarker] = [:]
        private var lastPins: [MapPin] = []

        init(_ parent: GoogleMapView) { self.parent = parent }

        func sync(pins: [MapPin], on mapView: GMSMapView) {
            guard pins != lastPins else { return }
            lastPins = pins

            let wanted = Set(pins.map(\.id))
            for (id, marker) in markers where !wanted.contains(id) {
                marker.map = nil
                markers[id] = nil
            }
            for pin in pins {
                let marker = markers[pin.id] ?? GMSMarker()
                marker.position = pin.coordinate
                marker.title = pin.title
                marker.userData = pin.id
                if let url = pin.photoURL {
                    // With a badge the image is wider on the right, so the pointer is left of center.
                    marker.groundAnchor = CGPoint(x: pin.count > 1 ? 29.0 / 68.0 : 0.5, y: 1)
                    marker.zIndex = 1 // fresh photos sit on top of old emoji pins
                    if let cached = Self.photoCache[url] {
                        marker.icon = Self.photoBubble(cached, isMine: pin.isMine, count: pin.count)
                    } else {
                        marker.icon = Self.emojiIcon(pin.emoji, isMine: pin.isMine, count: pin.count)
                        loadPhoto(url, for: pin)
                    }
                } else {
                    marker.groundAnchor = CGPoint(x: 0.5, y: 0.5)
                    marker.zIndex = 0
                    marker.icon = Self.emojiIcon(pin.emoji, isMine: pin.isMine, count: pin.count)
                }
                marker.map = mapView
                markers[pin.id] = marker
            }
        }

        private func loadPhoto(_ url: URL, for pin: MapPin) {
            Task { @MainActor [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data) else { return }
                Self.photoCache[url] = image
                // Only swap the icon if the pin still wants this photo.
                guard let self, let marker = self.markers[pin.id],
                      let current = self.lastPins.first(where: { $0.id == pin.id }),
                      current.photoURL == url else { return }
                marker.icon = Self.photoBubble(image, isMine: current.isMine, count: current.count)
            }
        }

        func mapView(_ mapView: GMSMapView, didTap marker: GMSMarker) -> Bool {
            if let id = marker.userData as? UUID, let onTap = parent.onTapPin {
                onTap(id)
                return true
            }
            return false
        }

        private static var photoCache: [URL: UIImage] = [:]

        /// A rounded photo thumbnail with a little pointer underneath, like a speech bubble.
        /// With `count` > 1, a red number badge shows how many poops are at this spot.
        static func photoBubble(_ photo: UIImage, isMine: Bool, count: Int = 1) -> UIImage {
            let side: CGFloat = 58
            let border: CGFloat = 3
            let pointer: CGFloat = 8
            let stack: CGFloat = count > 1 ? 10 : 0   // room for the badge
            let size = CGSize(width: side + stack, height: side + pointer + stack)
            let color = isMine ? UIColor.systemBrown : UIColor.systemBlue

            return UIGraphicsImageRenderer(size: size).image { ctx in
                let box = CGRect(x: 0, y: stack, width: side, height: side)

                // Pointer
                color.setFill()
                let tip = UIBezierPath()
                tip.move(to: CGPoint(x: side / 2 - pointer, y: box.maxY - 1))
                tip.addLine(to: CGPoint(x: side / 2, y: box.maxY + pointer))
                tip.addLine(to: CGPoint(x: side / 2 + pointer, y: box.maxY - 1))
                tip.close()
                tip.fill()

                // Frame
                UIBezierPath(roundedRect: box, cornerRadius: 14).fill()

                // Photo, cropped to a square
                let inner = box.insetBy(dx: border, dy: border)
                ctx.cgContext.saveGState()
                UIBezierPath(roundedRect: inner, cornerRadius: 11).addClip()
                let scale = max(inner.width / photo.size.width, inner.height / photo.size.height)
                let drawSize = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                photo.draw(in: CGRect(
                    x: inner.midX - drawSize.width / 2,
                    y: inner.midY - drawSize.height / 2,
                    width: drawSize.width,
                    height: drawSize.height
                ))
                ctx.cgContext.restoreGState()

                if count > 1 { drawBadge(count, topRightOf: box.offsetBy(dx: stack, dy: -stack)) }
            }
        }

        /// Red circle with a white number, like an app badge.
        static func drawBadge(_ count: Int, topRightOf box: CGRect) {
            let text = (count > 99 ? "99+" : "\(count)") as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let textSize = text.size(withAttributes: attrs)
            let diameter = max(20, textSize.width + 10)
            let badge = CGRect(x: box.maxX - diameter + 4, y: box.minY - 4, width: diameter, height: 20)
            UIColor.systemRed.setFill()
            UIBezierPath(roundedRect: badge, cornerRadius: 10).fill()
            UIColor.white.setStroke()
            let ring = UIBezierPath(roundedRect: badge, cornerRadius: 10)
            ring.lineWidth = 1.5
            ring.stroke()
            text.draw(at: CGPoint(x: badge.midX - textSize.width / 2, y: badge.midY - textSize.height / 2),
                      withAttributes: attrs)
        }

        /// Draws an emoji in a colored circle: brown for yours, blue for friends'.
        private static var iconCache: [String: UIImage] = [:]

        static func emojiIcon(_ emoji: String, isMine: Bool, count: Int = 1) -> UIImage {
            let key = "\(emoji)-\(isMine)-\(count)"
            if let cached = iconCache[key] { return cached }

            let pad: CGFloat = count > 1 ? 8 : 0  // room for the badge
            let circleSize = CGSize(width: 44, height: 44)
            let size = CGSize(width: circleSize.width + pad, height: circleSize.height + pad)
            let image = UIGraphicsImageRenderer(size: size).image { _ in
                let circleRect = CGRect(origin: CGPoint(x: 0, y: pad), size: circleSize)
                let circle = UIBezierPath(ovalIn: circleRect.insetBy(dx: 2, dy: 2))
                (isMine ? UIColor.systemBrown : UIColor.systemBlue).withAlphaComponent(0.35).setFill()
                circle.fill()
                UIColor.white.setStroke()
                circle.lineWidth = 2
                circle.stroke()

                let text = emoji as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 24)]
                let textSize = text.size(withAttributes: attrs)
                text.draw(
                    at: CGPoint(x: circleRect.midX - textSize.width / 2, y: circleRect.midY - textSize.height / 2),
                    withAttributes: attrs
                )
                if count > 1 { drawBadge(count, topRightOf: circleRect.offsetBy(dx: pad / 2, dy: -pad / 2)) }
            }
            iconCache[key] = image
            return image
        }
    }
}
