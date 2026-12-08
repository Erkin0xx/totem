import Foundation

// API Tisséo v2, documentation développeur du 7 mars 2022 (DOCUMENTATION_DEVELOPPEUR_API_2_FR),
// relue le 8 décembre 2026 ; data.gouv.fr annonce la version 2.1 avec les mêmes services.
// - Appel : GET https://api.tisseo.fr/v2/<service>.json?<paramètres>&key=<clé>. Sans clé : 401
//   « No key provided » en texte brut (observé le 8 décembre 2026).
// - Heures : heure de Paris, « YYYY-MM-DD hh:mm » ou « YYYY-MM-DD hh:mm:ss ».
// - Toute réponse porte `expirationDate` : durée de validité conseillée pour le cache.
// - Les valeurs numériques arrivent souvent en chaînes (« "x": "1.36" », « "realTime": "1" ») :
//   tout se lit de façon tolérante.
// - stops_schedules avec `timetableByArea=1` : passages regroupés par zone d'arrêt, puis par couple
//   ligne et direction ; `realTime` vaut alors 0 ou 1 (« yes » ou « no » sans regroupement) ;
//   `destination` est un objet (une liste sans regroupement, lue aussi par prudence).
// - Le temps réel ne concerne que les bus et tramways ; le métro est cadencé à la fréquence.
// - places : `term` de 3 caractères au moins ; `displayOnlyStopAreas=1` ne garde que les arrêts.
// - messages : `{ "message": {...}, "lines": [...] }`, `importanceLevel` normal ou important,
//   `scope` line, event ou global.
// À vérifier avec une vraie clé : enveloppe exacte de `stopAreas` (sous `departures` ou à la
// racine) et de `placesList` ; les deux formes sont acceptées.

/// Valeur JSON lue en texte quel que soit son type (chaîne, nombre, booléen).
struct TisseoText: Decodable, Sendable {
    let value: String

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let text = try? c.decode(String.self) {
            value = text
        } else if let number = try? c.decode(Int.self) {
            value = String(number)
        } else if let number = try? c.decode(Double.self) {
            value = String(number)
        } else if let flag = try? c.decode(Bool.self) {
            value = flag ? "1" : "0"
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Valeur illisible")
        }
    }

    /// « 1 », « yes », « true » : vrai.
    var isTrue: Bool {
        ["1", "yes", "true", "oui"].contains(value.trimmingCharacters(in: .whitespaces).lowercased())
    }
}

/// Une valeur ou une liste de valeurs : Tisséo varie selon les paramètres.
struct TisseoOneOrMany<Element: Decodable & Sendable>: Decodable, Sendable {
    let items: [Element]

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let many = try? c.decode([Element].self) {
            items = many
        } else {
            items = [try c.decode(Element.self)]
        }
    }
}

struct TisseoLineDTO: Decodable, Sendable {
    var id: TisseoText?
    var shortName: TisseoText?
    var name: TisseoText?
    var bgXmlColor: TisseoText?
    var fgXmlColor: TisseoText?

    var model: TransitLine {
        TransitLine(
            id: id?.value ?? "",
            shortName: shortName?.value ?? "",
            name: name?.value ?? "",
            backgroundHex: TisseoParser.hexColor(bgXmlColor?.value),
            foregroundHex: TisseoParser.hexColor(fgXmlColor?.value)
        )
    }
}

struct TisseoPlaceDTO: Decodable, Sendable {
    var id: TisseoText?
    var name: TisseoText?
    var label: TisseoText?
    var cityName: TisseoText?
    var className: TisseoText?
}

private struct TisseoScheduleResponse: Decodable {
    struct Departures: Decodable {
        var stopAreas: [StopArea]?
    }

    struct StopArea: Decodable {
        var id: TisseoText?
        var name: TisseoText?
        var schedules: [Schedule]?
    }

    struct Schedule: Decodable {
        var stop: TisseoPlaceDTO?
        var line: TisseoLineDTO?
        var destination: TisseoOneOrMany<TisseoPlaceDTO>?
        var journeys: [Journey]?
    }

    struct Journey: Decodable {
        var dateTime: TisseoText?
        var realTime: TisseoText?
    }

    var departures: Departures?
    var stopAreas: [StopArea]?
    var expirationDate: TisseoText?
}

private struct TisseoPlacesResponse: Decodable {
    struct PlacesList: Decodable {
        var place: [TisseoPlaceDTO]?
    }

    var placesList: PlacesList?
    var places: [TisseoPlaceDTO]?

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `placesList` est un objet `{ "place": [...] }`, ou directement la liste.
        if let list = try? c.decode(PlacesList.self, forKey: .placesList) {
            placesList = list
        } else if let items = try? c.decode([TisseoPlaceDTO].self, forKey: .placesList) {
            placesList = PlacesList(place: items)
        }
        places = try? c.decodeIfPresent([TisseoPlaceDTO].self, forKey: .places)
    }

    enum CodingKeys: String, CodingKey { case placesList, places }
}

private struct TisseoMessagesResponse: Decodable {
    struct Item: Decodable {
        var message: Body?
        var lines: [LineItem]?

        // Forme « à plat » tolérée : les champs du message directement dans l'élément.
        var id: TisseoText?
        var title: TisseoText?
        var content: TisseoText?
        var url: TisseoText?
        var importanceLevel: TisseoText?
        var scope: TisseoText?
    }

    struct Body: Decodable {
        var id: TisseoText?
        var title: TisseoText?
        var content: TisseoText?
        var url: TisseoText?
        var importanceLevel: TisseoText?
        var scope: TisseoText?
        var lines: [LineItem]?
    }

    /// Ligne impactée, seule ou enveloppée dans `{ "line": {...} }`.
    struct LineItem: Decodable {
        var line: TisseoLineDTO

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let wrapped = try? c.decode(TisseoLineDTO.self, forKey: .line) {
                line = wrapped
            } else {
                line = try TisseoLineDTO(from: decoder)
            }
        }

        enum CodingKeys: String, CodingKey { case line }
    }

    var messages: [Item]?
}

/// Réponses Tisséo lues en modèles de l'app. Fonctions pures, testées sur des réponses conformes
/// à la documentation.
enum TisseoParser {
    struct Schedules: Equatable, Sendable {
        var departures: [TransitDeparture]
        var expiresAt: Date?
    }

    static func schedules(_ data: Data, time: TimeContext) throws -> Schedules {
        let response = try JSONDecoder().decode(TisseoScheduleResponse.self, from: data)
        let areas = response.departures?.stopAreas ?? response.stopAreas ?? []
        var departures: [TransitDeparture] = []
        for area in areas {
            let stopId = area.id?.value ?? ""
            let stopName = area.name?.value ?? ""
            for schedule in area.schedules ?? [] {
                guard let line = schedule.line?.model, !line.id.isEmpty || !line.shortName.isEmpty else { continue }
                let destination = schedule.destination?.items.first
                for journey in schedule.journeys ?? [] {
                    guard let date = parseDate(journey.dateTime?.value, time: time) else { continue }
                    departures.append(TransitDeparture(
                        stopId: stopId,
                        stopName: stopName,
                        line: line,
                        destinationId: destination?.id?.value ?? "",
                        destinationName: destination?.name?.value ?? "",
                        date: date,
                        isRealTime: journey.realTime?.isTrue ?? false
                    ))
                }
            }
        }
        return Schedules(departures: departures.sorted { $0.date < $1.date },
                         expiresAt: parseDate(response.expirationDate?.value, time: time))
    }

    /// Couples ligne et direction desservis, pour le choix dans les Réglages.
    static func routes(_ departures: [TransitDeparture]) -> [TransitRoute] {
        var seen = Set<String>()
        var routes: [TransitRoute] = []
        for departure in departures where seen.insert(departure.routeKey).inserted {
            routes.append(TransitRoute(line: departure.line, destinationId: departure.destinationId,
                                       destinationName: departure.destinationName))
        }
        return routes.sorted {
            TransitRules.lineOrder($0.line, $1.line) ?? ($0.destinationName.localizedStandardCompare($1.destinationName) == .orderedAscending)
        }
    }

    /// Zones d'arrêt seules ; le reste (rues, adresses, lieux publics) est écarté.
    static func stops(_ data: Data) throws -> [TransitStop] {
        let response = try JSONDecoder().decode(TisseoPlacesResponse.self, from: data)
        let places = response.placesList?.place ?? response.places ?? []
        var seen = Set<String>()
        return places.compactMap { place -> TransitStop? in
            guard let id = place.id?.value, id.hasPrefix("stop_area:"), seen.insert(id).inserted else { return nil }
            if let kind = place.className?.value, !kind.isEmpty, kind != "stop" { return nil }
            let label = place.label?.value ?? ""
            let city = place.cityName?.value ?? cityFromLabel(label) ?? ""
            let name = place.name?.value.nonEmptyTrimmed ?? nameFromLabel(label)
            guard !name.isEmpty else { return nil }
            return TransitStop(id: id, name: name, cityName: city)
        }
    }

    static func messages(_ data: Data) throws -> [TransitDisruption] {
        let response = try JSONDecoder().decode(TisseoMessagesResponse.self, from: data)
        return (response.messages ?? []).compactMap { item -> TransitDisruption? in
            let body = item.message
            guard let id = (body?.id ?? item.id)?.value, !id.isEmpty else { return nil }
            let lines = (item.lines ?? body?.lines ?? []).map(\.line.model)
            let importance = (body?.importanceLevel ?? item.importanceLevel)?.value.lowercased() == "important"
                ? TransitImportance.important : .normal
            return TransitDisruption(
                id: id,
                title: cleanText((body?.title ?? item.title)?.value ?? ""),
                content: cleanText((body?.content ?? item.content)?.value ?? ""),
                url: ((body?.url ?? item.url)?.value).flatMap { URL(string: $0) },
                importance: importance,
                scope: ((body?.scope ?? item.scope)?.value ?? "").lowercased(),
                lines: lines
            )
        }
    }

    /// « 2026-12-08 14:25 » ou « 2026-12-08 14:25:30 », heure de Paris.
    static func parseDate(_ text: String?, time: TimeContext) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "T" })
        guard parts.count == 2 else { return nil }
        let day = parts[0].split(separator: "-").compactMap { Int($0) }
        let clock = parts[1].split(separator: ":").compactMap { Int($0) }
        guard day.count == 3, clock.count >= 2 else { return nil }
        var components = DateComponents()
        components.timeZone = time.timeZone
        components.year = day[0]
        components.month = day[1]
        components.day = day[2]
        components.hour = clock[0]
        components.minute = clock[1]
        components.second = clock.count > 2 ? clock[2] : 0
        return time.calendar.date(from: components)
    }

    /// `#e46809` en `#E46809` ; nil si ce n'est pas une couleur.
    static func hexColor(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let hex = text.hasPrefix("#") ? text : "#\(text)"
        return RGBColor(hex: hex)?.hex
    }

    /// « Esquirol (TOULOUSE) » : « Esquirol ».
    static func nameFromLabel(_ label: String) -> String {
        guard let open = label.lastIndex(of: "("), label.hasSuffix(")") else {
            return label.trimmingCharacters(in: .whitespaces)
        }
        return String(label[..<open]).trimmingCharacters(in: .whitespaces)
    }

    static func cityFromLabel(_ label: String) -> String? {
        guard let open = label.lastIndex(of: "("), label.hasSuffix(")") else { return nil }
        return String(label[label.index(after: open)..<label.index(before: label.endIndex)]).nonEmptyTrimmed
    }

    /// Le contenu JSON garde des `\n\t` explicites et parfois des balises : texte lisible sur une ligne.
    static func cleanText(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return result.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
