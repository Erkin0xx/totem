import Foundation

/// Erreurs de l'API Tisséo. La clé n'apparaît jamais dans un message ni un journal.
enum TisseoError: Error, Equatable, Sendable {
    case missingKey
    /// 401 ou 403 : clé absente, invalide ou révoquée.
    case unauthorized
    case rateLimited
    case server(Int)
    case offline
    case timeout
    case unreadable
    case dailyLimit
    case searchTooShort

    var message: String {
        switch self {
        case .missingKey: "Saisir la clé Tisséo dans Réglages, Trajets."
        case .unauthorized: "Clé Tisséo refusée. Vérifier la clé reçue par mail."
        case .rateLimited: "Tisséo limite les appels pour l'instant (code 429)."
        case .server(let code): "Tisséo est en erreur (code \(code))."
        case .offline: "Connexion impossible."
        case .timeout: "Tisséo met trop de temps à répondre."
        case .unreadable: "Réponse de Tisséo illisible."
        case .dailyLimit: "Limite de \(TransitPolicy.dailyRequestCap) appels par jour atteinte, reprise demain."
        case .searchTooShort: "Saisir au moins \(TransitSettingsRules.minimumSearchLength) lettres."
        }
    }
}

/// Appels à https://api.tisseo.fr/v2 (voir l'en-tête de `TisseoDecoding.swift`).
struct TisseoClient: Sendable {
    static let baseURL = URL(string: "https://api.tisseo.fr/v2/")!

    let transport: any HTTPTransport
    let time: TimeContext

    func schedulesRequest(stops: [TransitStopChoice], key: String) -> URLRequest {
        request("stops_schedules.json", [
            URLQueryItem(name: "stopsList", value: TransitRules.stopsList(stops)),
            URLQueryItem(name: "timetableByArea", value: "1"),
            URLQueryItem(name: "number", value: String(TransitRules.departuresPerGroup)),
            URLQueryItem(name: "displayRealTime", value: "1"),
        ], key: key)
    }

    /// Un passage par couple ligne et direction, pour lister ce que dessert l'arrêt.
    func routesRequest(stop: TransitStop, key: String) -> URLRequest {
        request("stops_schedules.json", [
            URLQueryItem(name: "stopAreaId", value: stop.id),
            URLQueryItem(name: "timetableByArea", value: "1"),
            URLQueryItem(name: "number", value: "1"),
        ], key: key)
    }

    func searchRequest(term: String, key: String) -> URLRequest {
        request("places.json", [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "displayOnlyStopAreas", value: "1"),
            URLQueryItem(name: "number", value: "8"),
        ], key: key)
    }

    func messagesRequest(key: String) -> URLRequest {
        request("messages.json", [URLQueryItem(name: "contentFormat", value: "text")], key: key)
    }

    func schedules(stops: [TransitStopChoice], key: String) async throws(TisseoError) -> TisseoParser.Schedules {
        let data = try await send(schedulesRequest(stops: stops, key: key))
        do {
            return try TisseoParser.schedules(data, time: time)
        } catch {
            throw .unreadable
        }
    }

    func routes(stop: TransitStop, key: String) async throws(TisseoError) -> [TransitRoute] {
        let data = try await send(routesRequest(stop: stop, key: key))
        do {
            return TisseoParser.routes(try TisseoParser.schedules(data, time: time).departures)
        } catch {
            throw .unreadable
        }
    }

    func search(term: String, key: String) async throws(TisseoError) -> [TransitStop] {
        let data = try await send(searchRequest(term: term, key: key))
        do {
            return try TisseoParser.stops(data)
        } catch {
            throw .unreadable
        }
    }

    func messages(key: String) async throws(TisseoError) -> [TransitDisruption] {
        let data = try await send(messagesRequest(key: key))
        do {
            return try TisseoParser.messages(data)
        } catch {
            throw .unreadable
        }
    }

    private func request(_ service: String, _ items: [URLQueryItem], key: String) -> URLRequest {
        var components = URLComponents(url: Self.baseURL.appending(path: service), resolvingAgainstBaseURL: false)!
        components.queryItems = items + [URLQueryItem(name: "key", value: key)]
        // URLComponents laisse « + » tel quel, que les serveurs lisent comme une espace.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest) async throws(TisseoError) -> Data {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch HTTPError.timeout {
            throw .timeout
        } catch {
            throw .offline
        }
        switch response.statusCode {
        case 200..<300: return data
        case 401, 403: throw .unauthorized
        case 429: throw .rateLimited
        default: throw .server(response.statusCode)
        }
    }
}
