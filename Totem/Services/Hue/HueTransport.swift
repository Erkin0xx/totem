import Foundation
import Security

/// Accès réseau au pont, injectable pour tester sans réseau.
protocol HueTransport: Sendable {
    /// Empreinte attendue du certificat du pont. Sans empreinte, toute connexion épinglée est refusée.
    func pin(_ fingerprint: String?)
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Flux d'événements : morceaux bruts du corps, au fil de l'eau.
    func events(for request: URLRequest) -> AsyncThrowingStream<Data, any Error>
    /// Premier contact (appairage) : accepte le certificat présenté et renvoie son empreinte SHA-256.
    func firstContact(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse, fingerprint: String?)
}

/// Transport réel : `URLSession` avec épinglage du certificat (voir `HuePinning`).
final class PinnedHueTransport: HueTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession
    private var delegate: HueTrustDelegate

    init() {
        let delegate = HueTrustDelegate(mode: .pinned(nil))
        self.delegate = delegate
        session = Self.makeSession(delegate: delegate)
    }

    func pin(_ fingerprint: String?) {
        let old: URLSession = lock.withLock {
            let old = session
            // Nouvelle session : une connexion gardée ouverte ne doit pas survivre à un changement d'empreinte.
            delegate = HueTrustDelegate(mode: .pinned(fingerprint))
            session = Self.makeSession(delegate: delegate)
            return old
        }
        old.finishTasksAndInvalidate()
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (session, delegate) = lock.withLock { (self.session, self.delegate) }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
            return (data, http)
        } catch {
            throw Self.map(error, delegate: delegate)
        }
    }

    func events(for request: URLRequest) -> AsyncThrowingStream<Data, any Error> {
        let (session, delegate) = lock.withLock { (self.session, self.delegate) }
        return AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
                    guard (200..<300).contains(http.statusCode) else {
                        throw HueRequestError.status(http.statusCode, "")
                    }
                    // Remis par ligne : assez fin pour le flux, sans un saut d'acteur par octet.
                    var line = Data()
                    for try await byte in bytes {
                        line.append(byte)
                        if byte == 0x0A {
                            continuation.yield(line)
                            line = Data()
                        }
                    }
                    if !line.isEmpty { continuation.yield(line) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.map(error, delegate: delegate))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func firstContact(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse, fingerprint: String?) {
        let delegate = HueTrustDelegate(mode: .capture)
        let session = Self.makeSession(delegate: delegate, ephemeral: true)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
            return (data, http, delegate.capturedFingerprint)
        } catch {
            throw Self.map(error, delegate: delegate)
        }
    }

    private static func makeSession(delegate: HueTrustDelegate, ephemeral: Bool = false) -> URLSession {
        let configuration: URLSessionConfiguration = ephemeral ? .ephemeral : .default
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    private static func map(_ error: any Error, delegate: HueTrustDelegate) -> any Error {
        if error is CancellationError { return error }
        guard let urlError = error as? URLError else { return error }
        let tlsFailures: Set<URLError.Code> = [.cancelled, .secureConnectionFailed, .serverCertificateUntrusted,
                                                .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
                                                .serverCertificateNotYetValid, .userCancelledAuthentication]
        if delegate.didRejectCertificate, tlsFailures.contains(urlError.code) { return HueError.certificateMismatch }
        switch urlError.code {
        case .cancelled: return CancellationError()
        case .timedOut: return HTTPError.timeout
        default: return HTTPError.offline
        }
    }
}

/// Décide de la confiance accordée au certificat du pont.
final class HueTrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    enum Mode {
        case pinned(String?)
        case capture
    }

    private let mode: Mode
    private let lock = NSLock()
    private var captured: String?
    private var rejected = false

    init(mode: Mode) {
        self.mode = mode
    }

    var capturedFingerprint: String? { lock.withLock { captured } }
    var didRejectCertificate: Bool { lock.withLock { rejected } }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let presented = Self.leafFingerprint(trust)
        switch mode {
        case .capture:
            guard let presented else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            lock.withLock { captured = presented }
            completionHandler(.useCredential, URLCredential(trust: trust))
        case .pinned(let pinned):
            switch HuePinning.decide(presented: presented, pinned: pinned) {
            case .accept:
                completionHandler(.useCredential, URLCredential(trust: trust))
            case .reject:
                lock.withLock { rejected = true }
                Log.hue.error("Certificat du pont refusé : empreinte différente de celle de l'appairage")
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
    }

    private static func leafFingerprint(_ trust: SecTrust) -> String? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else { return nil }
        return HuePinning.fingerprint(of: SecCertificateCopyData(leaf) as Data)
    }
}
