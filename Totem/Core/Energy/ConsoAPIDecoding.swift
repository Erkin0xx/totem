import Foundation

/// Réponse de Conso API depuis la migration vers l'API Enedis « Mesure synchrone V2 »
/// (novembre 2026). Exemple de courbe de charge :
/// `{"idPrm":"…","pas":…,"grandeur":[{"grandeurMetier":"CONS","grandeurPhysique":"PA","unite":"W",
/// "points":[{"v":"110","d":"2026-04-01 00:30:00","p":"PT30M","n":"B"}]}]}`.
/// `d` est la fin de l'intervalle, en heure locale française sans décalage.
struct ConsoMeasureResponse: Decodable, Sendable {
    var pas: String?
    var grandeur: [Grandeur]

    struct Grandeur: Decodable, Sendable {
        var grandeurMetier: String?
        var grandeurPhysique: String?
        var unite: String?
        var points: [Point]

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            grandeurMetier = c.value(.grandeurMetier, default: nil)
            grandeurPhysique = c.value(.grandeurPhysique, default: nil)
            unite = c.value(.unite, default: nil)
            points = c.value(.points, default: [])
        }

        private enum CodingKeys: String, CodingKey {
            case grandeurMetier, grandeurPhysique, unite, points
        }
    }

    struct Point: Decodable, Sendable {
        var d: String
        var v: Double?
        /// Durée ISO 8601 de l'intervalle (`PT30M`), présente sur la courbe de charge.
        var p: String?

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            d = try c.decode(String.self, forKey: .d)
            p = c.value(.p, default: nil)
            // Enedis envoie les valeurs en texte ; on accepte aussi un nombre, `null` reste absent.
            if let text = try? c.decodeIfPresent(String.self, forKey: .v) {
                v = Double(text.replacingOccurrences(of: ",", with: "."))
            } else {
                v = c.value(.v, default: nil)
            }
        }

        private enum CodingKeys: String, CodingKey {
            case d, v, p
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pas = c.value(.pas, default: nil)
        grandeur = c.value(.grandeur, default: [])
    }

    private enum CodingKeys: String, CodingKey {
        case pas, grandeur
    }

    /// Série de consommation : `CONS` si elle est nommée, sinon la première.
    var consumption: Grandeur? {
        grandeur.first { $0.grandeurMetier == "CONS" } ?? grandeur.first
    }
}

/// Corps d'erreur de Conso API : `{"status":401,"message":"…","error":{"error":"ADAM-ERR0002","error_description":"…"}}`.
struct ConsoErrorBody: Decodable, Sendable {
    var status: Int?
    var message: String?
    var code: String?
    var detail: String?

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.value(.status, default: nil)
        message = c.value(.message, default: nil)
        if let nested = try? c.decodeIfPresent(Nested.self, forKey: .error) {
            code = nested.error
            detail = nested.error_description
        } else {
            detail = c.value(.error, default: nil)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case status, message, error
    }

    private struct Nested: Decodable {
        var error: String?
        var error_description: String?
    }
}

enum ConsoAPIParser {
    /// Courbe de charge en mesures datées. Les horodatages locaux sont résolus à Paris ;
    /// au passage à l'heure d'hiver, une heure doublée qui ferait reculer le temps est
    /// prise dans sa seconde occurrence.
    static func loadCurve(_ response: ConsoMeasureResponse, time: TimeContext) -> [PowerSample] {
        guard let series = response.consumption else { return [] }
        let factor = wattsFactor(unit: series.unite)
        var samples: [PowerSample] = []
        var previousEnd: Date?
        for point in series.points {
            guard var end = localDateTime(point.d, time: time) else { continue }
            if let previousEnd, end <= previousEnd, end.addingTimeInterval(3600) > previousEnd {
                end = end.addingTimeInterval(3600)
            }
            previousEnd = end
            let seconds = durationSeconds(point.p ?? response.pas) ?? EnergyDayBuilder.slotSeconds
            samples.append(PowerSample(start: end.addingTimeInterval(-seconds), end: end, watts: point.v.map { $0 * factor }))
        }
        return samples
    }

    /// Consommation journalière : `d` au format `AAAA-MM-JJ`, valeur en Wh.
    static func daily(_ response: ConsoMeasureResponse, time: TimeContext) -> [DailyEnergyValue] {
        guard let series = response.consumption else { return [] }
        let factor = (series.unite?.lowercased() == "kwh") ? 1.0 : 0.001
        return series.points.compactMap { point in
            guard let value = point.v, let day = localDay(point.d, time: time) else { return nil }
            return DailyEnergyValue(day: day, kWh: value * factor)
        }
    }

    /// `PT30M`, `PT10M`, `PT1H`, `PT1H30M`.
    static func durationSeconds(_ text: String?) -> TimeInterval? {
        guard let text, text.hasPrefix("PT") else { return nil }
        var seconds: TimeInterval = 0
        var number = ""
        for character in text.dropFirst(2) {
            if character.isNumber {
                number.append(character)
                continue
            }
            guard let value = Double(number) else { return nil }
            switch character {
            case "H": seconds += value * 3600
            case "M": seconds += value * 60
            case "S": seconds += value
            default: return nil
            }
            number = ""
        }
        return number.isEmpty && seconds > 0 ? seconds : nil
    }

    /// `2026-04-01 00:30:00` ou `2026-04-01T00:30:00`, heure de Paris ; accepte aussi un ISO 8601 avec décalage.
    static func localDateTime(_ text: String, time: TimeContext) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.count > 19 {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: trimmed.replacingOccurrences(of: " ", with: "T")) { return date }
        }
        let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "T" })
        guard parts.count == 2 else { return nil }
        let dateParts = parts[0].split(separator: "-").compactMap { Int($0) }
        let timeParts = parts[1].split(separator: ":").compactMap { Int($0) }
        guard dateParts.count == 3, timeParts.count >= 2 else { return nil }
        var components = DateComponents()
        components.year = dateParts[0]
        components.month = dateParts[1]
        components.day = dateParts[2]
        components.hour = timeParts[0]
        components.minute = timeParts[1]
        components.second = timeParts.count > 2 ? timeParts[2] : 0
        // `24:00` ou `00:00` du lendemain marquent tous deux la fin de la dernière demi-heure.
        if components.hour == 24 {
            components.hour = 0
            guard let midnight = time.calendar.date(from: components) else { return nil }
            return time.startOfDay(midnight, offsetDays: 1)
        }
        return time.calendar.date(from: components)
    }

    static func localDay(_ text: String, time: TimeContext) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        return time.calendar.date(from: components).map { time.startOfDay($0) }
    }

    /// Format attendu par `dateDebut` et `dateFin` : jour civil à Paris, `AAAA-MM-JJ`.
    static func queryDay(_ date: Date, time: TimeContext) -> String {
        let parts = time.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 1, parts.day ?? 1)
    }

    private static func wattsFactor(unit: String?) -> Double {
        switch unit?.lowercased() {
        case "kw": 1000
        default: 1
        }
    }
}
