import Foundation
@testable import Totem

/// Réponses enregistrées de Conso API (module @bokub/linky 3.x, PRM anonymisé par le module).
enum ConsoFixtures {
    /// `courbe_de_charge_consommation?dateDebut=2026-04-01&dateFin=2026-04-02`.
    static let loadCurveApril1 = """
    {"idPrm":"11111111111111","etapeMetier":"BRUT","periode":{"dateDebut":"2026-04-01","dateFin":"2026-04-02"},
     "modeCalcul":"MESURE","grandeur":[{"grandeurMetier":"CONS","grandeurPhysique":"PA","unite":"W","points":[
            {"v":"110","d":"2026-04-01 00:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"408","d":"2026-04-01 01:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"112","d":"2026-04-01 01:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"372","d":"2026-04-01 02:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"138","d":"2026-04-01 02:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"190","d":"2026-04-01 03:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"270","d":"2026-04-01 03:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"140","d":"2026-04-01 04:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"2720","d":"2026-04-01 04:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"2092","d":"2026-04-01 05:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"1396","d":"2026-04-01 05:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"1216","d":"2026-04-01 06:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"768","d":"2026-04-01 06:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"516","d":"2026-04-01 07:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"246","d":"2026-04-01 07:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"352","d":"2026-04-01 08:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"204","d":"2026-04-01 08:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"712","d":"2026-04-01 09:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"1062","d":"2026-04-01 09:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"294","d":"2026-04-01 10:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"236","d":"2026-04-01 10:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"170","d":"2026-04-01 11:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"208","d":"2026-04-01 11:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"196","d":"2026-04-01 12:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"178","d":"2026-04-01 12:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"822","d":"2026-04-01 13:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"264","d":"2026-04-01 13:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"146","d":"2026-04-01 14:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"248","d":"2026-04-01 14:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"190","d":"2026-04-01 15:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"190","d":"2026-04-01 15:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"226","d":"2026-04-01 16:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"160","d":"2026-04-01 16:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"210","d":"2026-04-01 17:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"182","d":"2026-04-01 17:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"154","d":"2026-04-01 18:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"182","d":"2026-04-01 18:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"92","d":"2026-04-01 19:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"238","d":"2026-04-01 19:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"86","d":"2026-04-01 20:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"100","d":"2026-04-01 20:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"126","d":"2026-04-01 21:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"82","d":"2026-04-01 21:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"128","d":"2026-04-01 22:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"98","d":"2026-04-01 22:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"84","d":"2026-04-01 23:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"128","d":"2026-04-01 23:30:00","p":"PT30M","n":"B","iv":"0","ec":"0"},
            {"v":"100","d":"2026-04-02 00:00:00","p":"PT30M","n":"B","iv":"0","ec":"0"}
     ]}]}
    """

    /// `consommation_quotidienne?dateDebut=2026-04-01&dateFin=2026-04-04`.
    static let dailyApril1To3 = """
    {"idPrm":"11111111111111","etapeMetier":"BRUT","periode":{"dateDebut":"2026-04-01","dateFin":"2026-04-04"},
     "typeValeur":"GLOBALE","modeCalcul":"DIFF.INDEX","pas":"P1D","grandeur":[{"grandeurMetier":"CONS",
     "grandeurPhysique":"EA","unite":"Wh","points":[{"v":"9271","d":"2026-04-01"},{"v":"12724","d":"2026-04-02"},
     {"v":"14054","d":"2026-04-03"}],"calendrier":[]}],"contexte":[]}
    """

    /// Dates inversées : erreur d'Enedis relayée par Conso API.
    static let invertedDates = """
    {"status":400,"message":"The Enedis API returned an error","error":{"error":"ADAM-ERR0002","error_description":"La date de fin doit être supérieure à la date de début."}}
    """

    static let unauthorized = """
    {"status":401,"message":"Votre token est invalide ou ne permet pas d'accéder à ce PRM"}
    """

    static let blockedPage = "<!DOCTYPE html><title>Attention Required!</title><h1>Sorry, you have been blocked</h1>"

    /// Courbe de charge générée au même format, une valeur par demi-heure locale.
    /// `labels` : horodatages de fin d'intervalle tels qu'Enedis les écrit.
    static func loadCurve(labels: [String], watts: (Int) -> Int?) -> String {
        let points = labels.enumerated().map { index, label in
            let value = watts(index).map { "\"\($0)\"" } ?? "null"
            return #"{"v":\#(value),"d":"\#(label)","p":"PT30M","n":"B","iv":"0","ec":"0"}"#
        }
        return #"{"idPrm":"11111111111111","etapeMetier":"BRUT","modeCalcul":"MESURE","grandeur":[{"grandeurMetier":"CONS","grandeurPhysique":"PA","unite":"W","points":["#
            + points.joined(separator: ",") + "]}]}"
    }

    /// Fins de demi-heure de jours ordinaires de 48 demi-heures : `2026-12-06 00:30:00` … `2026-12-07 00:00:00`.
    static func labels(days: [String]) -> [String] {
        days.flatMap { day -> [String] in
            (1...48).map { slot in
                let minutes = slot * 30
                if minutes == 1440 { return "\(nextDay(day)) 00:00:00" }
                return "\(day) \(String(format: "%02d:%02d", minutes / 60, minutes % 60)):00"
            }
        }
    }

    static func nextDay(_ day: String) -> String {
        let time = TimeContext.paris
        let date = ConsoAPIParser.localDay(day, time: time)!
        return ConsoAPIParser.queryDay(time.startOfDay(date, offsetDays: 1), time: time)
    }

    static let emptyCurve = #"{"idPrm":"11111111111111","grandeur":[{"grandeurMetier":"CONS","unite":"W","points":[]}]}"#

    static func daily(_ values: [(String, Int)]) -> String {
        let points = values.map { #"{"v":"\#($0.1)","d":"\#($0.0)"}"# }.joined(separator: ",")
        return #"{"pas":"P1D","grandeur":[{"grandeurMetier":"CONS","unite":"Wh","points":["# + points + "]}]}"
    }
}

/// Transport enregistré : chaque route reçoit une réponse fabriquée à partir de la requête.
final class ConsoStubTransport: HTTPTransport, @unchecked Sendable {
    struct Reply {
        var status: Int
        var body: String
    }

    private let lock = NSLock()
    private var handler: @Sendable (URLRequest) throws -> Reply
    private(set) var requests: [URLRequest] = []

    init(_ handler: @escaping @Sendable (URLRequest) throws -> Reply) {
        self.handler = handler
    }

    func setConsoHandler(_ handler: @escaping @Sendable (URLRequest) throws -> Reply) {
        lock.withLock { self.handler = handler }
    }

    var recorded: [URLRequest] { lock.withLock { requests } }

    /// Réponse que donnerait ce transport, sans enregistrer la requête.
    func reply(_ request: URLRequest) throws -> Reply {
        try lock.withLock { handler }(request)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let handler = lock.withLock {
            requests.append(request)
            return self.handler
        }
        let reply = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        return (Data(reply.body.utf8), response)
    }
}

extension URLRequest {
    func consoQuery(_ name: String) -> String? {
        URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    var consoRoute: String? { url?.lastPathComponent }
}
