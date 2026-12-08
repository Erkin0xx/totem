import Foundation

/// Image radar : un instant et le chemin de ses tuiles sur l'hôte RainViewer.
struct RadarFrame: Hashable, Sendable, Codable {
    var time: Date
    var path: String
    /// Image de prévision immédiate (`nowcast`), absente de l'offre gratuite depuis le 1er janvier 2026.
    var isForecast: Bool
}

/// Contenu de `weather-maps.json` : hôte des tuiles et images disponibles.
struct RadarCatalog: Hashable, Sendable, Codable {
    var host: String
    var generated: Date
    var past: [RadarFrame]
    var nowcast: [RadarFrame]
    var fetchedAt: Date
}

/// Tuile Web Mercator.
struct RadarTilePath: Hashable, Sendable {
    var z: Int
    var x: Int
    var y: Int
}

/// Rectangle d'une tuile source, en fractions de sa largeur et de sa hauteur.
struct RadarCrop: Hashable, Sendable {
    var x: Double
    var y: Double
    var size: Double

    static let whole = RadarCrop(x: 0, y: 0, size: 1)
}

enum RadarParseError: LocalizedError, Equatable {
    case invalid
    case incomplete

    var errorDescription: String? {
        switch self {
        case .invalid: "Réponse du radar illisible."
        case .incomplete: "Réponse du radar incomplète."
        }
    }
}

/// API publique RainViewer (voir docs/decisions/011-radar-et-meteo-de-destination.md).
/// Offre gratuite depuis le 1er janvier 2026 : zoom 7 au plus, schéma Universal Blue seul,
/// 2 heures d'images passées toutes les 10 minutes, plus de prévision immédiate ni de satellite,
/// usage personnel. Aucune limite de requêtes n'est publiée officiellement : voir `RadarRequestBudget`.
enum RainViewer {
    static let catalogURL = URL(string: "https://api.rainviewer.com/public/weather-maps.json")!
    static let defaultHost = "https://tilecache.rainviewer.com"
    /// Au-delà, le serveur répond 200 avec une image « Zoom Level Not Supported » : jamais demandé.
    static let maxZoom = 7
    static let tileSize = 512
    /// Universal Blue, seul schéma encore servi (les autres numéros renvoient la même image).
    static let colorScheme = 2
    /// Lissage et neige distinguée.
    static let options = "1_1"
    static let requestTimeout: TimeInterval = 8
    static let attribution = "Radar RainViewer"
    static let attributionURL = URL(string: "https://www.rainviewer.com")!

    /// `{host}{path}/{size}/{z}/{x}/{y}/{color}/{options}.png`, nil au-delà du zoom servi.
    static func tileURL(host: String, frame: RadarFrame, tile: RadarTilePath) -> URL? {
        guard (0...maxZoom).contains(tile.z) else { return nil }
        let count = 1 << tile.z
        guard (0..<count).contains(tile.x), (0..<count).contains(tile.y) else { return nil }
        return URL(string: "\(host)\(frame.path)/\(tileSize)/\(tile.z)/\(tile.x)/\(tile.y)/\(colorScheme)/\(options).png")
    }

    static func request(_ url: URL) -> URLRequest {
        URLRequest(url: url, timeoutInterval: requestTimeout)
    }

    static func parse(_ data: Data, fetchedAt: Date) throws -> RadarCatalog {
        let response: CatalogResponse
        do {
            response = try JSONDecoder().decode(CatalogResponse.self, from: data)
        } catch {
            throw RadarParseError.invalid
        }
        guard let radar = response.radar else { throw RadarParseError.incomplete }
        func frames(_ items: [CatalogResponse.Frame]?, forecast: Bool) -> [RadarFrame] {
            (items ?? []).compactMap { item in
                guard let time = item.time, let path = item.path, path.hasPrefix("/") else { return nil }
                return RadarFrame(time: Date(timeIntervalSince1970: time), path: path, isForecast: forecast)
            }
            .sorted { $0.time < $1.time }
        }
        let past = frames(radar.past, forecast: false)
        guard !past.isEmpty else { throw RadarParseError.incomplete }
        let host = response.host.flatMap { $0.hasPrefix("https://") ? $0 : nil } ?? defaultHost
        return RadarCatalog(host: host,
                            generated: Date(timeIntervalSince1970: response.generated ?? past.last!.time.timeIntervalSince1970),
                            past: past,
                            nowcast: frames(radar.nowcast, forecast: true),
                            fetchedAt: fetchedAt)
    }

    private struct CatalogResponse: Decodable {
        struct Frame: Decodable {
            var time: Double?
            var path: String?
        }

        struct Radar: Decodable {
            var past: [Frame]?
            var nowcast: [Frame]?
        }

        var host: String?
        var generated: Double?
        var radar: Radar?
    }
}

/// Choix des images animées : les plus récentes, espacées, puis la prévision immédiate si elle existe.
enum RadarFrameSelection {
    /// Six images sur une heure : assez pour voir le déplacement, peu de tuiles à charger.
    static let pastCount = 6
    static let spacing: TimeInterval = 10 * 60
    /// Au-delà, le radar est présenté comme ancien (une image toutes les 10 minutes en temps normal).
    static let staleAfter: TimeInterval = 30 * 60

    static func frames(_ catalog: RadarCatalog, now: Date, count: Int = pastCount,
                       spacing: TimeInterval = spacing) -> [RadarFrame] {
        var picked: [RadarFrame] = []
        for frame in catalog.past.sorted(by: { $0.time > $1.time }) where frame.time <= now.addingTimeInterval(60) {
            if let last = picked.last, last.time.timeIntervalSince(frame.time) < spacing - 1 { continue }
            picked.append(frame)
            if picked.count == count { break }
        }
        let latest = picked.first?.time ?? .distantPast
        let forecast = catalog.nowcast.filter { $0.time > latest }.sorted { $0.time < $1.time }
        return picked.reversed() + forecast
    }

    static func isStale(_ frames: [RadarFrame], now: Date) -> Bool {
        guard let latest = frames.last(where: { !$0.isForecast }) else { return true }
        return now.timeIntervalSince(latest.time) > staleAfter
    }
}

/// Calculs de tuiles Web Mercator.
enum RadarTiles {
    /// Tuile contenant un point à un zoom donné.
    static func tile(for coordinates: Coordinates, zoom: Int) -> RadarTilePath {
        let n = Double(1 << zoom)
        let latitude = min(max(coordinates.latitude, -85.0511), 85.0511) * .pi / 180
        let x = (coordinates.longitude + 180) / 360 * n
        let y = (1 - log(tan(latitude) + 1 / cos(latitude)) / .pi) / 2 * n
        let last = Int(n) - 1
        return RadarTilePath(z: zoom, x: min(max(Int(x), 0), last), y: min(max(Int(y), 0), last))
    }

    /// Tuile à demander au serveur et partie à agrandir pour une tuile au-delà du zoom servi.
    static func source(for tile: RadarTilePath, maxZoom: Int = RainViewer.maxZoom) -> (tile: RadarTilePath, crop: RadarCrop) {
        guard tile.z > maxZoom else { return (tile, .whole) }
        let shift = tile.z - maxZoom
        let factor = 1 << shift
        let parent = RadarTilePath(z: maxZoom, x: tile.x >> shift, y: tile.y >> shift)
        let size = 1 / Double(factor)
        let crop = RadarCrop(x: Double(tile.x - parent.x * factor) * size, y: Double(tile.y - parent.y * factor) * size, size: size)
        return (parent, crop)
    }
}

/// Fenêtre glissante d'appels de tuiles. RainViewer ne publie pas de limite officielle ; le chiffre
/// de 100 par minute et par IP qui circule n'est pas garanti, d'où une marge nette en dessous.
/// Non persistée : elle porte sur la minute en cours, un relancement ne la contourne pas.
struct RadarRequestBudget: Sendable {
    static let window: TimeInterval = 60
    /// L'iPad partage l'IP de la maison avec d'autres appareils.
    static let limit = 60

    private(set) var stamps: [Date] = []
    var limit = Self.limit

    /// Réserve un appel si la fenêtre le permet.
    mutating func take(now: Date) -> Bool {
        stamps.removeAll { now.timeIntervalSince($0) >= Self.window }
        guard stamps.count < limit else { return false }
        stamps.append(now)
        return true
    }

    func remaining(now: Date) -> Int {
        limit - stamps.filter { now.timeIntervalSince($0) < Self.window }.count
    }
}

/// Radar troué : des tuiles ont échoué ou ont été refusées par le budget il y a peu.
enum RadarTileHealth {
    /// Deux minutes : la légende est relue chaque minute, une seule minute ferait clignoter l'avis.
    static let recentWindow: TimeInterval = 2 * 60

    static func isIncomplete(lastFailure: Date?, now: Date) -> Bool {
        guard let lastFailure else { return false }
        return now.timeIntervalSince(lastFailure) < recentWindow
    }
}

/// Politique de rafraîchissement de la liste d'images : seulement page visible, au plus toutes les
/// 10 minutes (une image toutes les 10 minutes), une minute d'attente après un échec.
enum RadarRefreshPolicy {
    static let catalogTTL: TimeInterval = 10 * 60
    static let failureBackoff: TimeInterval = 60

    static func shouldFetch(lastFetch: Date?, lastFailure: Date?, now: Date, isVisible: Bool, force: Bool) -> Bool {
        guard isVisible else { return false }
        if let lastFailure, now.timeIntervalSince(lastFailure) < failureBackoff { return false }
        if force { return true }
        guard let lastFetch else { return true }
        return now.timeIntervalSince(lastFetch) >= catalogTTL
    }
}

/// Animation du radar : lancée au toucher, quelques boucles puis arrêt sur l'image la plus récente.
/// Aucune boucle infinie : la page cachée, la Veille ou l'absence l'arrêtent aussi.
struct RadarPlayback: Equatable, Sendable {
    static let loops = 3
    static let stepInterval: Duration = .milliseconds(700)
    /// Pause sur l'image la plus récente entre deux boucles.
    static let holdInterval: Duration = .milliseconds(1500)

    private(set) var frameCount: Int
    private(set) var index: Int
    private(set) var remainingSteps = 0

    init(frameCount: Int) {
        self.frameCount = frameCount
        index = max(0, frameCount - 1)
    }

    var isPlaying: Bool { remainingSteps > 0 }
    var isOnLatest: Bool { index == lastIndex }
    private var lastIndex: Int { max(0, frameCount - 1) }

    /// Repart de la plus ancienne image ; une boucle compte `frameCount` images, la dernière comprise.
    mutating func play(loops: Int = Self.loops) {
        guard frameCount > 1 else { return }
        index = 0
        remainingSteps = frameCount * loops - 1
    }

    mutating func stop() {
        remainingSteps = 0
        index = lastIndex
    }

    /// Nouvelle liste d'images : on revient sur la plus récente, sans relancer.
    mutating func reset(frameCount: Int) {
        self.frameCount = frameCount
        stop()
    }

    /// Avance d'une image. Renvoie le délai avant la suivante, nil quand l'animation est finie.
    mutating func step() -> Duration? {
        guard isPlaying else { return nil }
        index = index == lastIndex ? 0 : index + 1
        remainingSteps -= 1
        guard isPlaying else { return nil }
        return index == lastIndex ? Self.holdInterval : Self.stepInterval
    }

    /// Délai avant la première avance après `play()`.
    static var firstDelay: Duration { stepInterval }

    /// L'animation ne tourne que page visible, application active, hors Veille, Bonne nuit et absence.
    mutating func enforce(isVisible: Bool) {
        if !isVisible, isPlaying { stop() }
    }
}

/// Légende de l'image affichée : « 14:20, il y a 10 min ».
enum RadarText {
    static func frameLabel(_ frame: RadarFrame, now: Date, format: FrenchFormat) -> String {
        let clock = format.clock(frame.time)
        if frame.isForecast { return "\(clock), prévision" }
        let minutes = max(0, Int(now.timeIntervalSince(frame.time) / 60))
        switch minutes {
        case 0: return "\(clock), à l'instant"
        case ..<60: return "\(clock), il y a \(minutes) min"
        default:
            let rest = minutes % 60
            return rest == 0 ? "\(clock), il y a \(minutes / 60) h" : "\(clock), il y a \(minutes / 60) h \(String(format: "%02d", rest))"
        }
    }
}
