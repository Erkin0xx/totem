import MapKit
import SwiftUI

/// Carte du radar. SwiftUI `Map` ne sait pas poser de tuiles sur iOS 17 : `MKMapView` et `MKTileOverlay`.
/// Une couche par image, toutes posées d'emblée : MapKit charge leurs tuiles une fois, et l'animation
/// ne fait que changer l'opacité des couches, sans nouvel appel.
struct RadarMapView: UIViewRepresentable {
    let home: Coordinates
    let host: String
    let frames: [RadarFrame]
    let index: Int
    let source: any RadarTileSource
    let isDark: Bool

    /// Environ 250 km de large à l'ouverture : la pluie qui arrive dans l'heure reste à l'écran.
    static let initialSpanMeters: CLLocationDistance = 250_000
    static let overlayAlpha: CGFloat = 0.75

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration
        map.overrideUserInterfaceStyle = isDark ? .dark : .light
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.showsUserLocation = false
        // Au plus près, environ zoom 10 : au-delà, la tuile de zoom 7 agrandie n'apporte plus rien.
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 40_000,
                                                        maxCenterCoordinateDistance: 2_000_000)
        context.coordinator.center(map, on: home)
        context.coordinator.update(map, host: host, frames: frames, index: index, source: source)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        map.overrideUserInterfaceStyle = isDark ? .dark : .light
        context.coordinator.center(map, on: home)
        context.coordinator.update(map, host: host, frames: frames, index: index, source: source)
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        map.removeOverlays(map.overlays)
        map.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private var overlays: [String: RadarTileOverlay] = [:]
        private var renderers: [String: MKTileOverlayRenderer] = [:]
        private var visiblePath: String?
        private var host: String?
        private var home: Coordinates?
        private let annotation = MKPointAnnotation()

        /// Recentre la carte et déplace la maison quand elle change dans les Réglages.
        func center(_ map: MKMapView, on home: Coordinates) {
            guard self.home != home else { return }
            self.home = home
            let center = CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude)
            // La borne d'abord : l'ancienne empêcherait la carte d'aller sur la nouvelle maison.
            map.cameraBoundary = MKMapView.CameraBoundary(coordinateRegion: MKCoordinateRegion(
                center: center, latitudinalMeters: 1_200_000, longitudinalMeters: 1_200_000))
            map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: RadarMapView.initialSpanMeters,
                                             longitudinalMeters: RadarMapView.initialSpanMeters), animated: false)
            annotation.coordinate = center
            annotation.title = "Maison"
            if map.annotations.isEmpty { map.addAnnotation(annotation) }
        }

        func update(_ map: MKMapView, host: String, frames: [RadarFrame], index: Int, source: any RadarTileSource) {
            if self.host != host {
                map.removeOverlays(Array(overlays.values))
                overlays = [:]
                renderers = [:]
                self.host = host
            }
            let wanted = Set(frames.map(\.path))
            for (path, overlay) in overlays where !wanted.contains(path) {
                map.removeOverlay(overlay)
                overlays[path] = nil
                renderers[path] = nil
            }
            for frame in frames where overlays[frame.path] == nil {
                let overlay = RadarTileOverlay(frame: frame, host: host, source: source)
                overlays[frame.path] = overlay
                map.addOverlay(overlay, level: .aboveRoads)
            }
            let current = frames.indices.contains(index) ? frames[index].path : frames.last?.path
            guard current != visiblePath else { return }
            visiblePath = current
            for (path, renderer) in renderers {
                setAlpha(renderer, visible: path == current)
            }
        }

        private func setAlpha(_ renderer: MKTileOverlayRenderer, visible: Bool) {
            let alpha = visible ? RadarMapView.overlayAlpha : 0
            guard renderer.alpha != alpha else { return }
            renderer.alpha = alpha
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let overlay = overlay as? RadarTileOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKTileOverlayRenderer(tileOverlay: overlay)
            renderer.alpha = overlay.frame.path == visiblePath ? RadarMapView.overlayAlpha : 0
            renderers[overlay.frame.path] = renderer
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            let view = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "maison")
            view.glyphImage = UIImage(systemName: "house.fill")
            view.markerTintColor = .systemOrange
            view.titleVisibility = .hidden
            view.displayPriority = .required
            return view
        }
    }
}

/// Couche d'une image radar : ses tuiles viennent de la source du service, jamais d'une URL directe.
final class RadarTileOverlay: MKTileOverlay, @unchecked Sendable {
    let frame: RadarFrame
    private let host: String
    private let source: any RadarTileSource

    init(frame: RadarFrame, host: String, source: any RadarTileSource) {
        self.frame = frame
        self.host = host
        self.source = source
        super.init(urlTemplate: nil)
        // 256 points par tuile, images de 512 px : nettes sur l'écran Retina.
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 0
        maximumZ = 12
        canReplaceMapContent = false
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let reply = TileReply(send: result)
        let tile = RadarTilePath(z: path.z, x: path.x, y: path.y)
        let source = self.source
        let frame = self.frame
        let host = self.host
        Task {
            let data = await source.tile(tile, frame: frame, host: host)
            reply.send(data, data == nil ? RadarTileError.unavailable : nil)
        }
    }
}

private enum RadarTileError: Error {
    case unavailable
}

/// MapKit appelle `loadTile` hors du fil principal et accepte la réponse depuis n'importe quel fil.
private struct TileReply: @unchecked Sendable {
    let send: (Data?, (any Error)?) -> Void
}
