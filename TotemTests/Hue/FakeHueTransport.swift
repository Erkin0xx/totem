import Foundation
@testable import Totem

/// Pont factice : réponses enregistrées, PUT mémorisés, flux d'événements piloté par le test.
final class FakeHueTransport: HueTransport, @unchecked Sendable {
    struct Sent: Equatable {
        var method: String
        var path: String
        var body: HueJSON?
        var key: String?
    }

    private let lock = NSLock()
    private var _responses: [String: (Int, String)] = [:]
    private var _sent: [Sent] = []
    private var _pinned: String?
    private var _offline = false
    private var _certificateRejected = false
    private var _failingPuts = false
    private var _failingPaths: Set<String> = []
    private var _heldPaths: Set<String> = []
    private var _held: [CheckedContinuation<Void, Never>] = []
    private var _pairing: [String] = []
    private var _streams: [AsyncThrowingStream<Data, any Error>.Continuation] = []
    private var _activeStreams = 0
    private var _greeting: String?

    let fingerprint = "ab12"

    init(resources: [String: String] = HueFixtures.responses) {
        for (type, body) in resources {
            _responses["/clip/v2/resource/\(type)"] = (200, body)
        }
    }

    var sent: [Sent] { lock.withLock { _sent } }
    var puts: [Sent] { sent.filter { $0.method == "PUT" } }
    var pinned: String? { lock.withLock { _pinned } }
    /// Flux ouverts depuis le début, fermés compris.
    var openStreams: Int { lock.withLock { _streams.count } }
    /// Flux encore en cours.
    var activeStreams: Int { lock.withLock { _activeStreams } }

    func setOffline(_ value: Bool) { lock.withLock { _offline = value } }
    func setCertificateRejected(_ value: Bool) { lock.withLock { _certificateRejected = value } }
    func setFailingPuts(_ value: Bool) { lock.withLock { _failingPuts = value } }
    /// Retient la réponse des PUT de ce chemin (requête enregistrée, pont lent) jusqu'à `releaseHeld()`.
    func hold(_ path: String) { lock.withLock { _ = _heldPaths.insert(path) } }

    func releaseHeld() {
        let held = lock.withLock {
            defer { _held = []; _heldPaths = [] }
            return _held
        }
        held.forEach { $0.resume() }
    }

    /// Fait échouer les PUT de ce chemin seulement, les autres réussissent.
    func setFailingPath(_ path: String, _ value: Bool = true) {
        lock.withLock { if value { _failingPaths.insert(path) } else { _failingPaths.remove(path) } }
    }
    func setResponse(_ path: String, status: Int, body: String) { lock.withLock { _responses[path] = (status, body) } }
    func queuePairing(_ bodies: [String]) { lock.withLock { _pairing += bodies } }
    /// Texte poussé dans chaque flux dès son ouverture, avant toute lecture.
    func setGreeting(_ text: String?) { lock.withLock { _greeting = text } }

    /// Pousse un morceau brut dans le dernier flux ouvert.
    func emit(_ text: String) {
        let stream = lock.withLock { _streams.last }
        stream?.yield(Data(text.utf8))
    }

    func closeStreams() {
        let streams = lock.withLock { _streams }
        for stream in streams { stream.finish() }
    }

    private func streamEnded() {
        lock.withLock { _activeStreams -= 1 }
    }

    // MARK: HueTransport

    func pin(_ fingerprint: String?) {
        lock.withLock { _pinned = fingerprint }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.path ?? ""
        let method = request.httpMethod ?? "GET"
        let body = request.httpBody.flatMap { try? HueJSON.parse($0) }
        let key = request.value(forHTTPHeaderField: "hue-application-key")
        let outcome: Result<(Int, String), any Error> = lock.withLock {
            _sent.append(Sent(method: method, path: path, body: body, key: key))
            if _certificateRejected { return .failure(HueError.certificateMismatch) }
            if _offline { return .failure(HTTPError.offline) }
            if method == "PUT" {
                let failing = _failingPuts || _failingPaths.contains(path)
                return .success(failing ? (503, #"{"errors":[{"description":"bridge busy"}],"data":[]}"#) : (200, #"{"errors":[],"data":[]}"#))
            }
            return .success(_responses[path] ?? (404, #"{"errors":[{"description":"not found"}],"data":[]}"#))
        }
        let (status, text) = try outcome.get()
        if method == "PUT", lock.withLock({ _heldPaths.contains(path) }) {
            await withCheckedContinuation { continuation in
                lock.withLock { _held.append(continuation) }
            }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (Data(text.utf8), response)
    }

    func events(for request: URLRequest) -> AsyncThrowingStream<Data, any Error> {
        let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        let (offline, greeting) = lock.withLock {
            _sent.append(Sent(method: "GET", path: request.url?.path ?? "", body: nil, key: request.value(forHTTPHeaderField: "hue-application-key")))
            _streams.append(continuation)
            _activeStreams += 1
            return (_offline, _greeting)
        }
        continuation.onTermination = { [weak self] _ in self?.streamEnded() }
        if offline { continuation.finish(throwing: HTTPError.offline) }
        continuation.yield(Data(": hi\n\n".utf8))
        if let greeting { continuation.yield(Data(greeting.utf8)) }
        return stream
    }

    func firstContact(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse, fingerprint: String?) {
        let next: String? = lock.withLock {
            _sent.append(Sent(method: request.httpMethod ?? "GET", path: request.url?.path ?? "",
                              body: request.httpBody.flatMap { try? HueJSON.parse($0) }, key: nil))
            if _offline { return nil }
            return _pairing.isEmpty ? #"[{"error":{"type":101,"description":"link button not pressed"}}]"# : _pairing.removeFirst()
        }
        guard let next else { throw HTTPError.offline }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (Data(next.utf8), response, fingerprint)
    }
}

struct FakeBridgeDiscovery: HueBridgeDiscovery {
    func discover(timeout: TimeInterval) async -> [BridgeCandidate] {
        [BridgeCandidate(id: "001788fffe000000", host: "192.168.1.20", name: "Hue Bridge - 000000")]
    }
}
