import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Radar de pluie : liste des images disponibles et tuiles à poser sur la carte.
@MainActor
protocol RadarService: TotemService {
    var catalog: RadarCatalog? { get }
    var status: FetchStatus { get }
    /// Source des tuiles, appelée par MapKit hors du fil principal.
    var tiles: any RadarTileSource { get }

    /// Relit la liste des images selon `RadarRefreshPolicy` : jamais page cachée.
    func refresh(isVisible: Bool, force: Bool) async
}

/// Tuiles PNG du radar à tout zoom : au-delà du zoom servi, la tuile parente est découpée et agrandie.
protocol RadarTileSource: Sendable {
    func tile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data?
}

/// Tuiles RainViewer : cache mémoire borné, appels dédoublonnés et budget par minute.
actor RainViewerTileLoader: RadarTileSource {
    /// Tuiles de 512 px du radar : quelques kilo-octets chacune, une centaine tient dans moins de 2 Mo.
    static let cacheLimit = 160

    private let transport: any HTTPTransport
    private let clock: any AppClock
    private var budget = RadarRequestBudget()
    private var cache: [String: Data] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private var lastBudgetWarning: Date?
    private var failures: [String: Date] = [:]
    static let failureMemory: TimeInterval = 60

    init(transport: any HTTPTransport, clock: any AppClock) {
        self.transport = transport
        self.clock = clock
    }

    func tile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data? {
        let (source, crop) = RadarTiles.source(for: path)
        guard let sourceData = await sourceTile(source, frame: frame, host: host) else { return nil }
        guard crop != .whole else { return sourceData }
        let key = "\(frame.path)/\(path.z)/\(path.x)/\(path.y)"
        if let cached = cached(key) { return cached }
        guard let scaled = RadarImage.crop(sourceData, crop: crop, size: RainViewer.tileSize) else { return nil }
        store(scaled, key: key)
        return scaled
    }

    private func sourceTile(_ path: RadarTilePath, frame: RadarFrame, host: String) async -> Data? {
        guard let url = RainViewer.tileURL(host: host, frame: frame, tile: path) else { return nil }
        let key = url.absoluteString
        if let cached = cached(key) { return cached }
        if let running = inFlight[key] { return await running.value }
        // MapKit redemande une tuile en échec à chaque redessin : l'échec est retenu une minute.
        if let failure = failures[key], clock.now.timeIntervalSince(failure) < Self.failureMemory { return nil }
        let task = Task<Data?, Never> { await self.download(url) }
        inFlight[key] = task
        let data = await task.value
        inFlight[key] = nil
        if let data {
            store(data, key: key)
            failures[key] = nil
        } else {
            failures[key] = clock.now
        }
        return data
    }

    /// Au-delà du budget de la minute, l'appel attend une place au lieu d'échouer.
    private func download(_ url: URL) async -> Data? {
        while !budget.take(now: clock.now) {
            let now = clock.now
            if lastBudgetWarning.map({ now.timeIntervalSince($0) >= RadarRequestBudget.window }) ?? true {
                lastBudgetWarning = now
                Log.weather.notice("Radar : budget de tuiles atteint pour la minute, tuiles suivantes différées")
            }
            do { try await clock.sleep(for: .seconds(budget.wait(now: now))) } catch { return nil }
        }
        do {
            let (data, response) = try await transport.data(for: RainViewer.request(url))
            guard (200..<300).contains(response.statusCode), !data.isEmpty else {
                Log.weather.error("Tuile radar refusée : \(response.statusCode)")
                return nil
            }
            return data
        } catch {
            Log.weather.error("Tuile radar indisponible : \(error.localizedDescription, privacy: .public)")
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
        if cache[key] == nil { order.append(key) }
        cache[key] = data
        while order.count > Self.cacheLimit {
            cache[order.removeFirst()] = nil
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
    let tiles: any RadarTileSource

    @ObservationIgnored private var lastFailure: Date?
    @ObservationIgnored private var running: Task<Void, Never>?

    private let transport: any HTTPTransport
    private let clock: any AppClock

    init(transport: any HTTPTransport, clock: any AppClock, tiles: (any RadarTileSource)? = nil) {
        self.transport = transport
        self.clock = clock
        self.tiles = tiles ?? RainViewerTileLoader(transport: transport, clock: clock)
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
