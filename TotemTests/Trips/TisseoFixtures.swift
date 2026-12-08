import Foundation
@testable import Totem

/// Réponses Tisséo reprises des exemples de la documentation développeur v2 (mars 2022),
/// complétées avec les champs décrits dans ses tableaux. Datées le 8 décembre 2026 à Paris.
enum TisseoFixtures {
    /// 8 décembre 2026, 8:00 à Paris.
    static let now = iso("2026-12-08T08:00:00+01:00")

    /// stops_schedules, `timetableByArea=1`, enveloppé dans `departures` : métro A à Arènes (horaire
    /// théorique) et tram T1 (temps réel, `realTime` en nombre).
    static let schedules = """
    {"departures":{"stopAreas":[{"name":"Arènes","id":"stop_area:SA_1520","cityName":"TOULOUSE","cityId":"admin:fr:31555",
    "schedules":[
    {"stop":{"id":"stop_point:SP_1521","name":"Arènes","operatorCode":"60001"},
     "line":{"id":"line:61","shortName":"A","color":"(227,0,26)","bgXmlColor":"#e3001a","fgXmlColor":"#FFFFFF","style":"rouge","network":"Tisséo","name":"Basso Cambo / Balma-Gramont"},
     "destination":{"id":"stop_area:SA_1408","name":"Balma-Gramont","cityName":"BALMA","cityId":"admin:fr:31044"},
     "journeys":[{"dateTime":"2026-12-08 08:02:00","realTime":"0","waiting_time":"00:02:00"},
                 {"dateTime":"2026-12-08 08:05:00","realTime":"0","waiting_time":"00:05:00"},
                 {"dateTime":"2026-12-08 08:09:00","realTime":"0","waiting_time":"00:09:00"}]},
    {"stop":{"id":"stop_point:SP_1522","name":"Arènes","operatorCode":"60002"},
     "line":{"id":"line:61","shortName":"A","bgXmlColor":"#e3001a","fgXmlColor":"#FFFFFF","network":"Tisséo","name":"Basso Cambo / Balma-Gramont"},
     "destination":{"id":"stop_area:SA_206","name":"Basso Cambo","cityName":"TOULOUSE"},
     "journeys":[{"dateTime":"2026-12-08 08:03:30","realTime":"0","waiting_time":"00:03:30"}]},
    {"stop":{"id":"stop_point:SP_1600","name":"Arènes","operatorCode":"70001"},
     "line":{"id":"line:122","shortName":"T1","bgXmlColor":"#00a88f","fgXmlColor":"#FFFFFF","network":"Tisséo","name":"Aéroconstellation / Palais de Justice"},
     "destination":{"id":"stop_area:SA_1700","name":"Palais de Justice","cityName":"TOULOUSE"},
     "journeys":[{"dateTime":"2026-12-08 08:07:12","realTime":1,"waiting_time":"00:07:12"},
                 {"dateTime":"2026-12-08 08:16","realTime":"1","waiting_time":"00:16:00"}]}
    ]}]},"expirationDate":"2026-12-08 08:01"}
    """

    /// Même forme que l'exemple de la documentation, `stopAreas` à la racine et `destination` en liste.
    static let schedulesRootStopAreas = """
    {"stopAreas":[{"name":"Météo","id":"stop_area:SA_444","cityName":"TOULOUSE","schedules":[
    {"stop":{"id":"stop_point:SP_176","name":"Météo","operatorCode":"4601"},
     "line":{"id":"line:143","shortName":"18","color":"(255,104,9)","bgXmlColor":"#e46809","fgXmlColor":"#FFFFFF","style":"orange","network":"Tisséo","name":"Basso Cambo / Cité Scolaire Rive-Gauche"},
     "destination":[{"id":"stop_area:SA_206","name":"Basso Cambo","cityName":"TOULOUSE","cityId":"admin:fr:31555"}],
     "journeys":[{"dateTime":"2014-06-29 16:36:00","realTime":"1","waiting_time":"00:03:05"},
                 {"dateTime":"2014-06-29 16:46:00","realTime":"yes","waiting_time":"00:13:20"},
                 {"dateTime":"pas une date","realTime":"1"}]}]}]}
    """

    /// places, `displayOnlyStopAreas=1` : arrêts, plus une rue pour vérifier le filtre.
    static let places = """
    {"placesList":{"place":[
    {"category":"Arrêts","className":"stop","id":"stop_area:SA_1033","key":"Esquirol TOULOUSE","label":"Esquirol (TOULOUSE)","rank":"1","x":"1.444","y":"43.600","cityName":"TOULOUSE","name":"Esquirol"},
    {"category":"Arrêts","className":"stop","id":"stop_area:SA_1034","label":"Esquirol Mairie (BALMA)","rank":"2","x":"1.49","y":"43.61"},
    {"category":"Rues","className":"road","key":"Rue Esquirol TOULOUSE","label":"Rue Esquirol (TOULOUSE)","rank":"3","x":"1.44","y":"43.60"},
    {"category":"Arrêts","className":"stop","id":"stop_area:SA_1033","label":"Esquirol (TOULOUSE)","rank":"4"}
    ]},"expirationDate":"2026-12-09 03:30"}
    """

    /// messages : forme de la documentation, lignes seules ou enveloppées.
    static let messages = """
    {"expirationDate":"2026-12-08 08:05","messages":[
    {"message":{"type":"trafic","id":"522","importanceLevel":"normal","scope":"line","title":"Ligne 21 - Déviation à Colomiers",
     "content":"Déviation à Colomiers\\n\\tEn raison de travaux, la ligne 21 est déviée.\\n\\tArrêts non desservis : Lautaret.","url":"http://www.tisseo.fr/node/522"},
     "lines":[{"id":"line:72","shortName":"21","name":"Basso Cambo / Colomiers Airbus","bgXmlColor":"#00c62d","fgXmlColor":"#FFFFFF","network":"Tisséo"}]},
    {"message":{"type":"trafic","id":"530","importanceLevel":"important","scope":"line","title":"Métro A : trafic interrompu entre Arènes et Basso Cambo",
     "content":"<p>Panne technique. Des bus relais sont mis en place.</p>","url":"https://www.tisseo.fr/node/530"},
     "lines":[{"line":{"id":"line:61","shortName":"A","name":"Basso Cambo / Balma-Gramont"}}]},
    {"message":{"type":"trafic","id":"531","importanceLevel":"important","scope":"global","title":"Grève du 10 décembre",
     "content":"Réseau perturbé toute la journée.","url":"https://www.tisseo.fr/node/531"},"lines":[]},
    {"message":{"type":"trafic","id":"532","importanceLevel":"normal","scope":"event","title":"Marché de Noël",
     "content":"Arrêt Capitole déplacé.","url":"https://www.tisseo.fr/node/532"},"lines":[]},
    {"message":{"type":"trafic","importanceLevel":"normal","scope":"line","title":"Sans identifiant"}}
    ]}
    """

    static let arenes = TransitStop(id: "stop_area:SA_1520", name: "Arènes", cityName: "TOULOUSE")
    static let lineA = TransitLine(id: "line:61", shortName: "A")
    static let lineT1 = TransitLine(id: "line:122", shortName: "T1")

    static func departure(_ line: TransitLine, to destination: String, at date: Date, stop: TransitStop = arenes,
                          realTime: Bool = false) -> TransitDeparture {
        TransitDeparture(stopId: stop.id, stopName: stop.name, line: line, destinationId: "stop_area:\(destination)",
                         destinationName: destination, date: date, isRealTime: realTime)
    }
}

extension URLRequest {
    /// Valeur d'un paramètre de la requête.
    func tisseoQuery(_ name: String) -> String? {
        guard let url else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    var tisseoService: String? { url?.lastPathComponent }
}
