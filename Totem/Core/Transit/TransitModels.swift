import Foundation

/// Zone d'arrêt Tisséo (arrêt logique, « Jean Jaurès »), qui regroupe les quais des deux sens.
struct TransitStop: Codable, Hashable, Sendable, Identifiable {
    /// `stop_area:SA_1033`, stable dans le temps d'après la documentation Tisséo.
    var id: String
    var name: String
    var cityName: String = ""

    init(id: String, name: String, cityName: String = "") {
        self.id = id
        self.name = name
        self.cityName = cityName
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: "")
        name = c.value(.name, default: "")
        cityName = c.value(.cityName, default: "")
    }
}

/// Ligne commerciale telle que Tisséo la décrit, couleurs comprises.
struct TransitLine: Codable, Hashable, Sendable {
    /// `line:61`.
    var id: String
    /// « A », « B », « T1 », « 14 ».
    var shortName: String
    var name: String = ""
    /// `#RRGGBB`.
    var backgroundHex: String?
    var foregroundHex: String?

    init(id: String, shortName: String, name: String = "", backgroundHex: String? = nil, foregroundHex: String? = nil) {
        self.id = id
        self.shortName = shortName
        self.name = name
        self.backgroundHex = backgroundHex
        self.foregroundHex = foregroundHex
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: "")
        shortName = c.value(.shortName, default: "")
        name = c.value(.name, default: "")
        backgroundHex = c.value(.backgroundHex, default: nil)
        foregroundHex = c.value(.foregroundHex, default: nil)
    }
}

/// Couple ligne et direction desservi à un arrêt : ce qu'on choisit dans les Réglages.
struct TransitRoute: Codable, Hashable, Sendable, Identifiable {
    var line: TransitLine
    /// Zone d'arrêt terminus, `stop_area:SA_206`.
    var destinationId: String
    var destinationName: String

    var id: String { "\(line.id)|\(destinationId)" }

    init(line: TransitLine, destinationId: String, destinationName: String) {
        self.line = line
        self.destinationId = destinationId
        self.destinationName = destinationName
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        line = c.value(.line, default: TransitLine(id: "", shortName: ""))
        destinationId = c.value(.destinationId, default: "")
        destinationName = c.value(.destinationName, default: "")
    }
}

/// Un arrêt suivi et, s'il y en a, les seuls couples ligne et direction à afficher.
struct TransitStopChoice: Codable, Hashable, Sendable, Identifiable {
    var stop: TransitStop
    /// Vide : toutes les lignes et directions de l'arrêt.
    var routes: [TransitRoute] = []

    var id: String { stop.id }

    init(stop: TransitStop, routes: [TransitRoute] = []) {
        self.stop = stop
        self.routes = routes
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stop = c.value(.stop, default: TransitStop(id: "", name: ""))
        routes = c.value(.routes, default: [])
    }
}

/// Réglages Trajets non secrets. La clé Tisséo est dans le trousseau.
struct TripsSettings: Codable, Equatable, Sendable {
    /// Un ou deux arrêts ; le premier alimente la carte d'accueil.
    var stops: [TransitStopChoice] = []
    /// Cadence des prochains passages quand la page Trajets ou la carte d'accueil est affichée.
    var refreshSeconds: Int = TransitPolicy.defaultRefreshSeconds

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stops = c.value(.stops, default: [])
        refreshSeconds = TransitSettingsRules.clampedRefresh(c.value(.refreshSeconds, default: TransitPolicy.defaultRefreshSeconds))
    }
}

/// Prochain passage d'un véhicule à un arrêt.
struct TransitDeparture: Codable, Hashable, Sendable {
    var stopId: String
    var stopName: String
    var line: TransitLine
    var destinationId: String
    var destinationName: String
    var date: Date
    /// Horaire réestimé par GPS ; sinon horaire théorique de la fiche horaire (toujours le cas
    /// du métro, cadencé à la fréquence d'après la documentation Tisséo).
    var isRealTime: Bool

    var routeKey: String { "\(line.id)|\(destinationId.isEmpty ? destinationName : destinationId)" }
}

/// Importance d'un message d'information réseau.
enum TransitImportance: String, Codable, Sendable {
    case normal
    /// Affiché en page d'accueil de tisseo.fr : panne métro, neige, grève.
    case important
}

/// Message d'information trafic (perturbation, déviation, travaux).
struct TransitDisruption: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var content: String
    var url: URL?
    var importance: TransitImportance
    /// `line`, `event` ou `global`.
    var scope: String
    var lines: [TransitLine]
}

/// Ce que la page Trajets affiche : passages et messages bruts, triés et filtrés à l'affichage.
struct TransitBoard: Equatable, Sendable {
    var departures: [TransitDeparture]
    var disruptions: [TransitDisruption]
    var fetchedAt: Date
}

/// Résultat du bouton « Tester » des Réglages.
struct TransitTestOutcome: Equatable, Sendable {
    var success: Bool
    var message: String
}
