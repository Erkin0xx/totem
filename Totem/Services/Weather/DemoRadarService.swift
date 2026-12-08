import CoreGraphics
import Foundation

/// Radar de démonstration : treize images toutes les 10 minutes et une bande de pluie qui avance vers
/// l'est-nord-est et arrive sur la maison dans 20 minutes, comme la pluie dans l'heure de la démo.
@MainActor
@Observable
final class DemoRadarService: RadarService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var catalog: RadarCatalog?
    private(set) var status = FetchStatus.idle
    let lastTileFailure: Date? = nil
    let retryAt: Date? = nil
    let tiles: any RadarTileSource

    private let clock: any AppClock

    init(clock: any AppClock, home: Coordinates) {
        self.clock = clock
        tiles = DemoRadarTileSource(home: home)
        build()
    }

    func refresh(isVisible: Bool, force: Bool) async {
        guard RadarRefreshPolicy.shouldFetch(lastFetch: catalog?.fetchedAt, lastFailure: nil, now: clock.now,
                                             isVisible: isVisible, force: force) else { return }
        build()
    }

    private func build() {
        let now = clock.now
        let step: TimeInterval = 10 * 60
        let latest = (now.timeIntervalSince1970 / step).rounded(.down) * step
        let past = (0..<13).reversed().map { ago in
            RadarFrame(time: Date(timeIntervalSince1970: latest - Double(ago) * step), path: "/demo/\(ago)", isForecast: false)
        }
        catalog = RadarCatalog(host: "demo", generated: now, past: past, nowcast: [], fetchedAt: now)
        status = .loaded
    }
}

/// Tuiles dessinées sur place : aucune requête en démo.
struct DemoRadarTileSource: RadarTileSource {
    let home: Coordinates

    /// Cellule de pluie : position au moment de l'image la plus récente, en kilomètres depuis la maison.
    private struct Cell {
        var eastKm: Double
        var northKm: Double
        var lengthKm: Double
        var widthKm: Double
        var intensity: Double
    }

    /// Vers l'est-nord-est à 45 km/h : la bande principale touche la maison 20 minutes après la dernière image.
    private static let velocityKmPerMinute = (east: 0.70, north: 0.25)
    private static let cells: [Cell] = [
        Cell(eastKm: -15, northKm: -5, lengthKm: 70, widthKm: 22, intensity: 0.9),
        Cell(eastKm: -60, northKm: -45, lengthKm: 40, widthKm: 18, intensity: 0.6),
        Cell(eastKm: -95, northKm: 30, lengthKm: 55, widthKm: 26, intensity: 0.35),
        Cell(eastKm: 70, northKm: 60, lengthKm: 30, widthKm: 14, intensity: 0.25),
    ]

    func setActive(_ active: Bool) async {}

    func purge() async {}

    func tile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data? {
        let minutesAgo = Double(frame.path.split(separator: "/").last.flatMap { Int($0) } ?? 0) * 10
        let size = RainViewer.tileSize
        let worldPixels = Double(size) * Double(1 << path.z)
        let kmPerDegreeLatitude = 111.0
        let kmPerDegreeLongitude = 111.0 * cos(home.latitude * .pi / 180)
        return RadarImage.render(size: size) { context in
            // CoreGraphics a l'origine en bas : on retourne pour dessiner en coordonnées de tuile.
            context.translateBy(x: 0, y: CGFloat(size))
            context.scaleBy(x: 1, y: -1)
            for cell in Self.cells {
                let east = cell.eastKm - Self.velocityKmPerMinute.east * minutesAgo
                let north = cell.northKm - Self.velocityKmPerMinute.north * minutesAgo
                let center = Coordinates(latitude: home.latitude + north / kmPerDegreeLatitude,
                                         longitude: home.longitude + east / kmPerDegreeLongitude)
                let point = Self.pixel(center, worldPixels: worldPixels)
                let origin = (x: point.x - Double(path.x * size), y: point.y - Double(path.y * size))
                let pixelsPerKm = worldPixels / (40_075 * cos(home.latitude * .pi / 180))
                let length = cell.lengthKm * pixelsPerKm
                let width = cell.widthKm * pixelsPerKm
                guard origin.x + length > 0, origin.x - length < Double(size),
                      origin.y + length > 0, origin.y - length < Double(size) else { continue }
                Self.drawCell(context, x: origin.x, y: origin.y, length: length, width: width, intensity: cell.intensity)
            }
        }
    }

    private static func pixel(_ coordinates: Coordinates, worldPixels: Double) -> (x: Double, y: Double) {
        let latitude = coordinates.latitude * .pi / 180
        let x = (coordinates.longitude + 180) / 360 * worldPixels
        let y = (1 - log(tan(latitude) + 1 / cos(latitude)) / .pi) / 2 * worldPixels
        return (x, y)
    }

    /// Ellipses concentriques aux teintes du schéma Universal Blue : bleu clair en bordure, foncé au cœur.
    private static func drawCell(_ context: CGContext, x: Double, y: Double, length: Double, width: Double, intensity: Double) {
        let layers: [(scale: Double, red: Double, green: Double, blue: Double, alpha: Double)] = [
            (1.0, 0.53, 0.81, 0.98, 0.55),
            (0.7, 0.18, 0.56, 0.93, 0.7),
            (0.45, 0.05, 0.35, 0.80, 0.8),
            (0.22, 0.95, 0.85, 0.25, 0.85),
        ]
        let visible = max(1, Int((Double(layers.count) * intensity).rounded(.up)))
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: -0.35)
        for layer in layers.prefix(visible) {
            context.setFillColor(red: layer.red, green: layer.green, blue: layer.blue, alpha: layer.alpha)
            let w = length * layer.scale
            let h = width * layer.scale
            context.fillEllipse(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        }
        context.restoreGState()
    }
}
