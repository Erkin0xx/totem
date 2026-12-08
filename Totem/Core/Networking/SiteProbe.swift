import Foundation
import os

/// Vérification HTTPS d'un site : code, temps de réponse et fin de validité du certificat.
/// Point d'injection : les tests fournissent des résultats écrits à la main.
protocol SiteProbing: Sendable {
    func probe(_ url: URL, timeout: TimeInterval) async -> SiteProbeResult
}

/// `URLSession` éphémère par vérification, avec un délégué de tâche qui lit le certificat pendant l'évaluation
/// de confiance. Une session neuve force une poignée de main TLS : une connexion réutilisée ne repasserait pas
/// par le délégué. Avec `bytes(for:)`, iOS 17 ne transmet pas l'épreuve au délégué de session, seulement à celui
/// de la tâche (vérifié dans le simulateur). Seuls les en-têtes sont attendus, le corps n'est pas téléchargé.
struct URLSessionSiteProbe: SiteProbing {
    func probe(_ url: URL, timeout: TimeInterval) async -> SiteProbeResult {
        let capture = TrustCapture()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("Totem (surveillance de sites)", forHTTPHeaderField: "User-Agent")
        let clock = ContinuousClock()
        let started = clock.now
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: capture)
            let elapsed = clock.now - started
            bytes.task.cancel()
            guard let http = response as? HTTPURLResponse else {
                return SiteProbeResult(certificateExpiry: capture.expiry, failure: .other("Réponse inattendue"))
            }
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            let failure: SiteFailure? = (200..<400).contains(http.statusCode) ? nil : .http(http.statusCode)
            return SiteProbeResult(statusCode: http.statusCode, responseTime: seconds,
                                   certificateExpiry: capture.expiry, failure: failure)
        } catch let error as URLError {
            return SiteProbeResult(certificateExpiry: capture.expiry, failure: Self.failure(for: error.code))
        } catch {
            return SiteProbeResult(certificateExpiry: capture.expiry, failure: .other(error.localizedDescription))
        }
    }

    static func failure(for code: URLError.Code) -> SiteFailure {
        switch code {
        case .timedOut:
            .timeout
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            .deviceOffline
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .networkConnectionLost:
            .unreachable
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired:
            .certificate
        default:
            .other("Erreur réseau \(code.rawValue)")
        }
    }
}

/// Délégué de tâche : note la fin de validité du premier certificat présenté (celui de l'adresse
/// surveillée, avant une éventuelle redirection) puis laisse le système juger la confiance.
private final class TrustCapture: NSObject, URLSessionTaskDelegate, Sendable {
    private let state = OSAllocatedUnfairLock<Date?>(initialState: nil)

    var expiry: Date? { state.withLock { $0 } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust,
           let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
           let leaf = chain.first {
            let date = CertificateDER.notValidAfter(SecCertificateCopyData(leaf) as Data)
            state.withLock { current in
                if current == nil { current = date }
            }
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
