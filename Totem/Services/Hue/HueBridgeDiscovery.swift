import Foundation
import Network

/// Recherche des ponts Hue sur le réseau local.
protocol HueBridgeDiscovery: Sendable {
    func discover(timeout: TimeInterval) async -> [BridgeCandidate]
}

/// Bonjour `_hue._tcp` avec `NWBrowser`, puis résolution de l'adresse IPv4 de chaque service.
struct BonjourBridgeDiscovery: HueBridgeDiscovery {
    func discover(timeout: TimeInterval) async -> [BridgeCandidate] {
        await BonjourSearch().run(timeout: timeout)
    }
}

/// Une recherche. Tout l'état vit sur une file série ; l'objet n'est partagé qu'avec elle.
private final class BonjourSearch: @unchecked Sendable {
    private let queue = DispatchQueue(label: "fr.piegelin.totem.hue.discovery")
    private var browser: NWBrowser?
    private var connections: [String: NWConnection] = [:]
    private var found: [String: BridgeCandidate] = [:]
    private var continuation: CheckedContinuation<[BridgeCandidate], Never>?

    func run(timeout: TimeInterval) async -> [BridgeCandidate] {
        await withCheckedContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.begin(timeout: timeout)
            }
        }
    }

    private func begin(timeout: TimeInterval) {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_hue._tcp", domain: "local."), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.handle(results)
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state {
                Log.hue.error("Recherche Bonjour en échec : \(error.localizedDescription, privacy: .public)")
                self?.finish()
            }
        }
        self.browser = browser
        browser.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.finish()
        }
    }

    private func handle(_ results: Set<NWBrowser.Result>) {
        for result in results {
            guard case .service(let name, _, _, _) = result.endpoint, connections[name] == nil else { continue }
            var bridgeId: String?
            if case .bonjour(let record) = result.metadata {
                bridgeId = record["bridgeid"]
            }
            resolve(result.endpoint, name: name, bridgeId: bridgeId)
        }
    }

    private func resolve(_ endpoint: NWEndpoint, name: String, bridgeId: String?) {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        connections[name] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .ready:
                if case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint, let address = Self.address(host) {
                    let id = bridgeId?.lowercased() ?? address
                    self.found[id] = BridgeCandidate(id: id, host: address, name: name)
                }
                connection.cancel()
            case .failed, .waiting:
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private static func address(_ host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let address):
            return "\(address)".components(separatedBy: "%").first
        case .name(let name, _):
            return name
        case .ipv6:
            return nil
        @unknown default:
            return nil
        }
    }

    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        browser?.cancel()
        browser = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
        let candidates = found.values.sorted { $0.name < $1.name }
        Log.hue.info("Recherche Bonjour terminée : \(candidates.count) pont(s)")
        continuation.resume(returning: candidates)
    }
}
