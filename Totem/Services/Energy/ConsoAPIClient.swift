import Foundation

// Conso API (https://conso.boris.sh), documentation relue le 7 décembre 2026
// (pages Documentation, Migration 2026, Blocage par IP, Accueil) et module @bokub/linky 3.x :
// - Route : GET https://conso.boris.sh/api/:type?pointId=<PRM>&dateDebut=AAAA-MM-JJ&dateFin=AAAA-MM-JJ.
//   Depuis le 26 novembre 2026, Enedis a coupé l'ancienne API : `daily_consumption` et
//   `consumption_load_curve` (avec `prm`, `start`, `end`) répondent 404. Nouveaux types :
//   `consommation_quotidienne` (Wh par jour) et `courbe_de_charge_consommation` (W moyens,
//   pas `PT30M`, horodatage de fin d'intervalle en heure locale, sans décalage).
// - `dateDebut` incluse, `dateFin` exclue. Courbe de charge : une semaine par appel au plus.
// - En-têtes : `Authorization: Bearer <jeton>` ; `User-Agent` qui identifie l'app, demandé aux
//   applications ; `Accept: application/json`.
// - Codes : 200 ; 400 requête invalide, inutile de réessayer ; 401 jeton invalide ou PRM non
//   autorisé ; 500 erreur Enedis ou Conso API, réessayer plus tard ; 403 « Sorry, you have been
//   blocked » : IP bloquée pour abus, sans recours.
// - Débit : 5 requêtes par seconde et 10 000 par heure pour tout le service ; une requête par
//   jour et par PRM conseillée, deux ou trois au plus avec les nouvelles tentatives, entre 6 h et
//   10 h, à une minute non ronde. Données de la veille publiées vers 8 h, parfois 10 h ; rien à
//   10 h : réessayer l'après-midi, sinon le lendemain. Voir `EnergyFetchPolicy`.
// À vérifier avec un vrai jeton : forme de la courbe les jours de changement d'heure et réponse
// quand la collecte horaire n'est pas activée (traitée comme une courbe vide).

/// Erreurs de Conso API. Seul le code HTTP est gardé : le détail renvoyé par Enedis peut
/// contenir le PRM, il n'est ni journalisé ni affiché.
enum ConsoAPIError: Error, Equatable, Sendable {
    case unauthorized
    /// 400, ou 403 en JSON (refus d'Enedis).
    case rejected(Int)
    /// 403 du pare-feu de Conso API : adresse IP bloquée pour excès de requêtes.
    case blocked
    case notFound
    case rateLimited
    case server(Int)
    case offline
    case timeout
    case unreadable

    /// Inutile de réessayer le jour même : seule une correction des réglages peut aider.
    var halts: Bool {
        switch self {
        case .unauthorized, .rejected, .blocked: true
        default: false
        }
    }

    var message: String {
        switch self {
        case .unauthorized:
            "Jeton Conso API refusé ou PRM non autorisé (code 401)."
        case .rejected(let code):
            "Requête refusée par Conso API (code \(code)). Vérifier le PRM."
        case .blocked:
            "Adresse IP bloquée par Conso API pour excès de requêtes (code 403)."
        case .notFound:
            "Donnée introuvable chez Conso API (code 404)."
        case .rateLimited:
            "Conso API est saturé (code 429)."
        case .server(let code):
            "Conso API ou Enedis en erreur (code \(code))."
        case .offline:
            "Connexion impossible."
        case .timeout:
            "Conso API met trop de temps à répondre."
        case .unreadable:
            "Réponse de Conso API illisible."
        }
    }
}

struct ConsoAPIClient: Sendable {
    static let baseURL = URL(string: "https://conso.boris.sh/api/")!

    let transport: any HTTPTransport
    let time: TimeContext
    var userAgent: String = ConsoAPIClient.defaultUserAgent

    /// Nom et version de l'app, sans donnée personnelle.
    static var defaultUserAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "Totem-iPad/\(version) (tableau de bord domestique)"
    }

    func makeRequest(_ fetch: EnergyFetchRequest, prm: String, token: String) -> URLRequest {
        var components = URLComponents(url: Self.baseURL.appending(path: fetch.route.rawValue), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "pointId", value: prm),
            URLQueryItem(name: "dateDebut", value: ConsoAPIParser.queryDay(fetch.start, time: time)),
            URLQueryItem(name: "dateFin", value: ConsoAPIParser.queryDay(fetch.end, time: time)),
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// Jours reçus pour la plage demandée. Une plage sans aucune mesure donne une liste vide.
    func fetch(_ fetch: EnergyFetchRequest, prm: String, token: String) async throws(ConsoAPIError) -> [EnergyDay] {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.data(for: makeRequest(fetch, prm: prm, token: token))
        } catch HTTPError.offline {
            throw .offline
        } catch HTTPError.timeout {
            throw .timeout
        } catch {
            throw .offline
        }

        guard (200..<300).contains(response.statusCode) else {
            switch response.statusCode {
            case 400: throw .rejected(400)
            case 401: throw .unauthorized
            // Le pare-feu de Conso API répond une page HTML ; un 403 d'Enedis arrive en JSON.
            case 403:
                let isEnedis = (try? JSONDecoder().decode(ConsoErrorBody.self, from: data)) != nil
                throw isEnedis ? .rejected(403) : .blocked
            case 404: throw .notFound
            case 429: throw .rateLimited
            default: throw .server(response.statusCode)
            }
        }

        let decoded: ConsoMeasureResponse
        do {
            decoded = try JSONDecoder().decode(ConsoMeasureResponse.self, from: data)
        } catch {
            throw .unreadable
        }
        let days: [EnergyDay] = switch fetch.route {
        case .loadCurve:
            EnergyDayBuilder.days(from: ConsoAPIParser.loadCurve(decoded, time: time), time: time)
        case .daily:
            EnergyDayBuilder.days(from: ConsoAPIParser.daily(decoded, time: time), time: time)
        }
        // Enedis peut déborder de la plage demandée : on ne garde que les jours demandés.
        return days.filter { $0.date >= fetch.start && $0.date < fetch.end }
    }
}
