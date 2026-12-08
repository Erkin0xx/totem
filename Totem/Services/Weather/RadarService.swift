import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Radar de pluie : liste des images disponibles et tuiles à poser sur la carte.
@MainActor
protocol RadarService: TotemService {
    var catalog: RadarCatalog? { get }
    var status: FetchStatus { get }
    /// Dernière tuile en échec ou refusée par le budget, pour signaler un radar troué.
    var lastTileFailure: Date? { get }
    /// Fin de l'attente après un échec de la liste d'images, annoncée par « Réessayer ».
    var retryAt: Date? { get }
    /// Source des tuiles, appelée par MapKit hors du fil principal.
    var tiles: any RadarTileSource { get }

    /// Relit la liste des images selon `RadarRefreshPolicy` : jamais page cachée.
    func refresh(isVisible: Bool, force: Bool) async
}

/// Tuiles PNG du radar à tout zoom : au-delà du zoom servi, la tuile parente est découpée et agrandie.
protocol RadarTileSource: Sendable {
    func tile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data?
    /// Page inactive : plus aucun appel, appels en cours annulés, cache vidé.
    func setActive(_ active: Bool) async
    /// Avertissement mémoire : cache vidé.
    func purge() async
}

/// Tuiles RainViewer : cache mémoire borné en octets, appels dédoublonnés et budget par minute.
actor RainViewerTileLoader: RadarTileSource {
    /// Tuiles de 512 px de quelques kilo-octets : 8 Mo couvrent largement 6 images de la carte.
    static let cacheByteLimit = 8 * 1024 * 1024
    /// MapKit redemande une tuile en échec à chaque redessin : l'échec est retenu une minute.
    static let failureMemory: TimeInterval = 60
    /// Les échecs sont remontés à l'interface au plus toutes les 30 secondes.
    static let reportInterval: TimeInterval = 30

    private let transport: any HTTPTransport
    private let clock: any AppClock
    private let byteLimit: Int
    private let onFailure: @Sendable (Date) -> Void
    private var budget = RadarRequestBudget()
    private var cache: [String: Data] = [:]
    private var order: [String] = []
    private(set) var cachedBytes = 0
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private var failures: [String: Date] = [:]
    private var lastBudgetWarning: Date?
    private var lastReport: Date?
    private var isActive = true

    init(transport: any HTTPTransport, clock: any AppClock, byteLimit: Int = cacheByteLimit,
         onFailure: @escaping @Sendable (Date) -> Void = { _ in }) {
        self.transport = transport
        self.clock = clock
        self.byteLimit = byteLimit
        self.onFailure = onFailure
    }

    func tile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data? {
        guard isActive else { return nil }
        let (source, crop) = RadarTiles.source(for: path)
        guard crop != .whole else { return await sourceTile(source, frame: frame, host: host) }
        let key = "\(host)\(frame.path)/crop/\(path.z)/\(path.x)/\(path.y)"
        if let cached = cached(key) { return cached }
        guard let sourceData = await sourceTile(source, frame: frame, host: host), isActive,
              let scaled = RadarImage.crop(sourceData, crop: crop, size: RainViewer.tileSize) else { return nil }
        store(scaled, key: key)
        return scaled
    }

    func setActive(_ active: Bool) {
        isActive = active
        guard !active else { return }
        for task in inFlight.values { task.cancel() }
        clear()
    }

    func purge() {
        clear()
    }

    private func clear() {
        cache = [:]
        order = []
        cachedBytes = 0
        failures = [:]
    }

    private func sourceTile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data? {
        guard let url = RainViewer.tileURL(host: host, frame: frame, tile: path) else { return nil }
        let key = url.absoluteString
        if let cached = cached(key) { return cached }
        if let running = inFlight[key] { return await running.value }
        let now = clock.now
        if let failure = failures[key], now.timeIntervalSince(failure) < Self.failureMemory { return nil }
        // Au-delà du budget, la tuile reste vide : MapKit la redemandera au prochain déplacement de la carte.
        guard budget.take(now: now) else {
            if lastBudgetWarning.map({ now.timeIntervalSince($0) >= RadarRequestBudget.window }) ?? true {
                lastBudgetWarning = now
                Log.weather.notice("Radar : budget de tuiles atteint pour la minute, tuiles suivantes laissées vides")
            }
            report(now)
            return nil
        }
        let task = Task<Data?, Never> { await self.download(url) }
        inFlight[key] = task
        let data = await task.value
        inFlight[key] = nil
        guard isActive else { return nil }
        if let data {
            store(data, key: key)
            failures[key] = nil
        } else {
            failures[key] = clock.now
            report(clock.now)
        }
        return data
    }

    private func report(_ now: Date) {
        guard lastReport.map({ now.timeIntervalSince($0) >= Self.reportInterval }) ?? true else { return }
        lastReport = now
        onFailure(now)
    }

    private func download(_ url: URL) async -> Data? {
        do {
            let (data, response) = try await transport.data(for: RainViewer.request(url))
            guard (200..<300).contains(response.statusCode), !data.isEmpty else {
                Log.weather.error("Tuile radar refusée : \(response.statusCode)")
                return nil
            }
            return data
        } catch {
            if !Task.isCancelled {
                Log.weather.error("Tuile radar indisponible : \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }

    private func cached(_ key: String) -> Data? {
        guard let data = cache[key] else { return nil }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
            order.append(key)
        }
        return data
    }

    private func store(_ data: Data, key: String) {
        if let old = cache[key] {
            cachedBytes -= old.count
        } else {
            order.append(key)
        }
        cache[key] = data
        cachedBytes += data.count
        while cachedBytes > byteLimit, !order.isEmpty {
            let oldest = order.removeFirst()
            cachedBytes -= cache.removeValue(forKey: oldest)?.count ?? 0
        }
    }
}

/// Découpe et agrandissement de tuiles PNG, sans UIKit pour rester hors du fil principal.
enum RadarImage {
    static func crop(_ data: Data, crop: RadarCrop, size: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = Double(image.width)
        let height = Double(image.height)
        let rect = CGRect(x: crop.x * width, y: crop.y * height, width: crop.size * width, height: crop.size * height).integral
        guard let part = image.cropping(to: rect) else { return nil }
        return render(size: size) { context in
            context.interpolationQuality = .medium
            context.draw(part, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
    }

    /// Dessine dans un contexte RGBA transparent et encode en PNG.
    static func render(size: Int, draw: (CGContext) -> Void) -> Data? {
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(context)
        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// RainViewer appelé directement, sans clé (usage personnel).
@MainActor
@Observable
final class LiveRadarService: RadarService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var catalog: RadarCatalog?
    private(set) var status = FetchStatus.idle
    fileprivate(set) var lastTileFailure: Date?
    let tiles: any RadarTileSource

    @ObservationIgnored private var lastFailure: Date?
    @ObservationIgnored private var running: Task<Void, Never>?

    private let transport: any HTTPTransport
    private let clock: any AppClock

    var retryAt: Date? {
        lastFailure.map { $0.addingTimeInterval(RadarRefreshPolicy.failureBackoff) }
    }

    init(transport: any HTTPTransport, clock: any AppClock, tiles: (any RadarTileSource)? = nil) {
        self.transport = transport
        self.clock = clock
        let relay = TileFailureRelay()
        self.tiles = tiles ?? RainViewerTileLoader(transport: transport, clock: clock) { date in
            Task { @MainActor in relay.service?.lastTileFailure = date }
        }
        relay.service = self
    }

    func refresh(isVisible: Bool, force: Bool) async {
        if let running {
            await running.value
            return
        }
        guard RadarRefreshPolicy.shouldFetch(lastFetch: catalog?.fetchedAt, lastFailure: lastFailure, now: clock.now,
                                             isVisible: isVisible, force: force) else { return }
        let task = Task { await self.fetch() }
        running = task
        await task.value
        running = nil
    }

    private func fetch() async {
        if catalog == nil { status = .loading }
        do {
            let (data, response) = try await transport.data(for: RainViewer.request(RainViewer.catalogURL))
            guard (200..<300).contains(response.statusCode) else { throw HTTPError.status(response.statusCode, nil) }
            let now = clock.now
            let value = try RainViewer.parse(data, fetchedAt: now)
            catalog = value
            lastFailure = nil
            status = .loaded
            health = .ok
            Log.weather.info("Radar : \(value.past.count) images passées, \(value.nowcast.count) de prévision")
        } catch {
            lastFailure = clock.now
            let message = error.localizedDescription
            Log.weather.error("Radar indisponible : \(message, privacy: .public)")
            if catalog != nil {
                status = .stale(message)
                health = .degraded("Radar hors ligne.")
            } else {
                status = .failed(message)
                health = .unavailable(message)
            }
        }
    }
}

/// Le chargeur de tuiles est créé avant que le service existe : il le rejoint par ce relais.
@MainActor
private final class TileFailureRelay {
    weak var service: LiveRadarService?
}
