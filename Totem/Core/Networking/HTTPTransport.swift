import Foundation

/// Point d'injection réseau : les tests fournissent des réponses enregistrées.
protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

enum HTTPError: LocalizedError, Equatable {
    case notHTTP
    case status(Int, String?)
    case timeout
    case offline

    var errorDescription: String? {
        switch self {
        case .notHTTP: "Réponse inattendue."
        case .status(429, _): "Trop de demandes, réessaie dans un instant."
        case .status(401, _), .status(403, _): "Accès refusé."
        case .status(let code, _): "Le service a répondu avec une erreur (\(code))."
        case .timeout: "Le service met trop de temps à répondre."
        case .offline: "Connexion impossible."
        }
    }
}

struct URLSessionTransport: HTTPTransport {
    var session: URLSession = .shared

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
            return (data, http)
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw HTTPError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                throw HTTPError.offline
            default: throw error
            }
        }
    }
}
