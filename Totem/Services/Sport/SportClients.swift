import Foundation

/// Échec d'un appel sport, sans détail sensible.
enum SportFetchError: Error, Equatable, Sendable {
    case offline
    case timeout
    case status(Int)
    case unreadable
    case apiSports(ApiSportsProblem)

    var message: String {
        switch self {
        case .offline: "Connexion impossible."
        case .timeout: "Le service met trop de temps à répondre."
        case .status(429): "Trop de demandes, nouvel essai plus tard."
        case .status(401), .status(403): "Accès refusé."
        case .status(let code): "Le service a répondu avec une erreur (\(code))."
        case .unreadable: "Réponse illisible."
        case .apiSports(let problem): problem.message
        }
    }
}

enum SportUserAgent {
    /// Nom et version de l'app, sans donnée personnelle.
    static var value: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "Totem-iPad/\(version) (tableau de bord domestique)"
    }
}

struct JolpicaClient: Sendable {
    static let baseURL = URL(string: "https://api.jolpi.ca/ergast/f1/")!

    let transport: any HTTPTransport
    var userAgent: String = SportUserAgent.value

    func makeRequest(path: String) -> URLRequest {
        // `appending(path:)` doublerait la barre finale des routes Jolpica (« current// »).
        var components = URLComponents(string: Self.baseURL.absoluteString + path)!
        components.queryItems = [URLQueryItem(name: "limit", value: "100")]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func path(for request: SportRequest) -> String? {
        switch request {
        case .f1Calendar(let season): "\(season)/"
        case .f1Drivers(let season): "\(season)/driverstandings/"
        case .f1Constructors(let season): "\(season)/constructorstandings/"
        case .f1Results(let season, let round): "\(season)/\(round)/results/"
        case .f1Qualifying(let season, let round): "\(season)/\(round)/qualifying/"
        default: nil
        }
    }

    func fetch(path: String) async throws(SportFetchError) -> Data {
        let (data, response) = try await SportHTTP.send(makeRequest(path: path), transport: transport)
        guard (200..<300).contains(response.statusCode) else { throw .status(response.statusCode) }
        return data
    }
}

struct ApiSportsClient: Sendable {
    static let baseURL = URL(string: "https://v1.rugby.api-sports.io/")!
    static let keyHeader = "x-apisports-key"

    let transport: any HTTPTransport

    func makeRequest(path: String, query: [String: String], key: String) -> URLRequest {
        var components = URLComponents(url: Self.baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20
        request.setValue(key, forHTTPHeaderField: Self.keyHeader)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func route(for request: SportRequest) -> (path: String, query: [String: String])? {
        switch request {
        case .rugbyTeam(let team, let season): ("games", ["team": String(team), "season": String(season)])
        case .rugbyTable(let league, let season): ("standings", ["league": String(league), "season": String(season)])
        case .rugbyGame(let id): ("games", ["id": String(id)])
        default: nil
        }
    }

    /// Réponse brute et quota restant annoncé. Une erreur dans `errors` remonte même avec un 200.
    func fetch(path: String, query: [String: String], key: String) async throws(SportFetchError) -> (Data, remaining: Int?) {
        let (data, response) = try await SportHTTP.send(makeRequest(path: path, query: query, key: key), transport: transport)
        let remaining = (response.value(forHTTPHeaderField: "x-ratelimit-requests-remaining")).flatMap { Int($0) }
        if let problem = ApiSportsParser.problem(data) { throw .apiSports(problem) }
        guard (200..<300).contains(response.statusCode) else {
            switch response.statusCode {
            case 401, 403: throw .apiSports(.token("Accès refusé"))
            case 429: throw .apiSports(.rateLimit)
            default: throw .status(response.statusCode)
            }
        }
        return (data, remaining)
    }
}

enum SportHTTP {
    static func send(_ request: URLRequest, transport: any HTTPTransport) async throws(SportFetchError) -> (Data, HTTPURLResponse) {
        do {
            return try await transport.data(for: request)
        } catch HTTPError.timeout {
            throw .timeout
        } catch {
            throw .offline
        }
    }
}
