import Foundation
import Network

/// Navigation Bonjour sur `_airplay._tcp` et `_raop._tcp` (déclarés dans `NSBonjourServices`).
@MainActor
@Observable
final class LiveAirPlayMonitor: AirPlayMonitor {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var receiverVisible = false
    private(set) var visibleReceivers: [String] = []

    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private var receiverName = ""
    @ObservationIgnored private var namesByType: [String: Set<String>] = [:]
    @ObservationIgnored private var browsers: [String: NWBrowser] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    private static let serviceTypes = ["_airplay._tcp", "_raop._tcp"]
    /// `kDNSServiceErr_PolicyDenied` : l'accès au réseau local a été refusé dans les Réglages de l'iPad.
    private static let policyDenied: Int32 = -65570

    private enum Event: Sendable {
        case results(Set<String>)
        case ready
        case waiting(NWError)
        case failed(NWError)
    }

    init(clock: any AppClock) {
        self.clock = clock
    }

    func start(receiverName: String) {
        self.receiverName = receiverName
        recompute()
        for type in Self.serviceTypes where browsers[type] == nil {
            startBrowser(type)
        }
    }

    func stop() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
        browsers.values.forEach { $0.cancel() }
        browsers.removeAll()
    }

    private func startBrowser(_ type: String) {
        let (events, continuation) = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingNewest(8))
        let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { results, _ in
            let names = results.compactMap { result -> String? in
                if case .service(let name, _, _, _) = result.endpoint { return name }
                return nil
            }
            continuation.yield(.results(Set(names)))
        }
        browser.stateUpdateHandler = { state in
            switch state {
            case .ready: continuation.yield(.ready)
            case .waiting(let error): continuation.yield(.waiting(error))
            case .failed(let error):
                continuation.yield(.failed(error))
                continuation.finish()
            case .cancelled: continuation.finish()
            case .setup: break
            @unknown default: break
            }
        }
        browsers[type] = browser
        tasks[type] = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                await self.handle(event, type: type)
            }
        }
        browser.start(queue: .global(qos: .utility))
        Log.music.info("Recherche AirPlay lancée : \(type, privacy: .public)")
    }

    private func handle(_ event: Event, type: String) async {
        switch event {
        case .results(let names):
            namesByType[type] = names
            recompute()
        case .ready:
            health = .ok
        case .waiting(let error):
            Log.music.notice("Recherche AirPlay en attente (\(type, privacy: .public)) : \(error.debugDescription, privacy: .public)")
            health = Self.isPolicyDenied(error)
                ? .unavailable("Accès au réseau local refusé : Réglages de l'iPad, Totem, Réseau local.")
                : .degraded("Réseau local injoignable.")
        case .failed(let error):
            Log.music.error("Recherche AirPlay en échec (\(type, privacy: .public)) : \(error.debugDescription, privacy: .public)")
            health = .degraded("Recherche AirPlay interrompue, nouvelle tentative.")
            browsers[type]?.cancel()
            browsers[type] = nil
            namesByType[type] = nil
            recompute()
            try? await clock.sleep(for: .seconds(5))
            guard !Task.isCancelled, browsers[type] == nil else { return }
            startBrowser(type)
        }
    }

    private func recompute() {
        let names = namesByType.values.flatMap { $0 }
        let receivers = AirPlayNames.receivers(from: names)
        if receivers != visibleReceivers { visibleReceivers = receivers }
        let visible = AirPlayNames.isVisible(receiverName, among: names)
        if visible != receiverVisible {
            receiverVisible = visible
            Log.music.info("Récepteur AirPlay \(visible ? "visible" : "absent", privacy: .public)")
        }
    }

    private static func isPolicyDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return code == policyDenied }
        return false
    }
}
