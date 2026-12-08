import Foundation

/// Une période de vacances scolaires d'une zone.
struct SchoolHoliday: Codable, Identifiable, Equatable, Sendable {
    /// « Vacances de Noël », « Pont de l'Ascension ».
    var name: String
    var zone: String
    /// Premier jour sans classe, minuit à Paris.
    var start: Date
    /// Jour de la reprise, minuit à Paris, exclu.
    var end: Date
    /// Seul le début est publié (« Début des vacances d'été ») : `end` vaut alors le lendemain de `start`.
    var isStartOnly: Bool
    /// Fin publiée égale au début : `end` est posée au lendemain par Totem, ce n'est pas une reprise connue.
    var hasSyntheticEnd: Bool

    var id: String { "\(zone)|\(name)|\(start.timeIntervalSince1970)" }

    init(name: String, zone: String, start: Date, end: Date, isStartOnly: Bool = false, hasSyntheticEnd: Bool = false) {
        self.name = name
        self.zone = zone
        self.start = start
        self.end = end
        self.isStartOnly = isStartOnly
        self.hasSyntheticEnd = hasSyntheticEnd || isStartOnly
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        zone = try c.decode(String.self, forKey: .zone)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        isStartOnly = c.value(.isStartOnly, default: false)
        hasSyntheticEnd = c.value(.hasSyntheticEnd, default: isStartOnly)
    }
}

enum SchoolHolidayStatus: Equatable, Sendable {
    /// `daysUntilReturn` : jours jusqu'à la reprise ; nil si la reprise n'est pas publiée.
    case inProgress(SchoolHoliday, daysUntilReturn: Int?)
    case upcoming(SchoolHoliday, daysUntilStart: Int)
    case none

    var holiday: SchoolHoliday? {
        switch self {
        case .inProgress(let holiday, _), .upcoming(let holiday, _): holiday
        case .none: nil
        }
    }
}

/// Cache du calendrier scolaire (`school-holidays-cache`).
struct SchoolHolidayCache: Codable, Equatable, Sendable {
    var zone: String?
    var holidays: [SchoolHoliday] = []
    var fetchedAt: Date?
    var lastAttempt: Date?
    var lastAttemptZone: String?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        zone = c.value(.zone, default: nil)
        holidays = c.lossyArray(.holidays)
        fetchedAt = c.value(.fetchedAt, default: nil)
        lastAttempt = c.value(.lastAttempt, default: nil)
        lastAttemptZone = c.value(.lastAttemptZone, default: nil)
    }
}

enum SchoolHolidayFetchPolicy {
    /// Le calendrier est publié des années à l'avance : une lecture par semaine au plus.
    static let maxAge: TimeInterval = 7 * 86_400
    /// Écart minimal entre deux tentatives pour une même zone, réussies ou non.
    static let retryGap: TimeInterval = 6 * 3600

    static func shouldFetch(cache: SchoolHolidayCache, zone: String, now: Date) -> Bool {
        if let lastAttempt = cache.lastAttempt, cache.lastAttemptZone == zone,
           now.timeIntervalSince(lastAttempt) < retryGap, now >= lastAttempt {
            return false
        }
        guard cache.zone == zone, let fetchedAt = cache.fetchedAt, now >= fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) >= maxAge
    }

    /// Lecture permise seulement quand la page Quotidien est regardée : ni écran dédié (Veille, Bonne nuit,
    /// Invité, Réglages), ni écran noir d'absence.
    static func isWatched(page: Page?, hasScreen: Bool, isBlackout: Bool, isGoodNight: Bool, isAbsent: Bool) -> Bool {
        page == .life && !hasScreen && !isBlackout && !isGoodNight && !isAbsent
    }
}

/// Jeu « fr-en-calendrier-scolaire » de data.education.gouv.fr (Opendatasoft, API Explore v2.1, sans clé).
enum SchoolHolidayAPI {
    static let recordsURL = URL(string: "https://data.education.gouv.fr/api/explore/v2.1/catalog/datasets/fr-en-calendrier-scolaire/records")!

    /// Périodes de la zone finies depuis moins de 60 jours ou à venir, regroupées côté serveur : chaque académie
    /// de la zone répète les mêmes dates, `group_by` les fusionne et tient sous la limite de 100 lignes. Les
    /// 60 jours gardent un été publié avec son seul début (fin égale au début) ; `status` fait le tri.
    static func request(zone: String, now: Date, time: TimeContext) -> URLRequest {
        let since = time.startOfDay(now, offsetDays: -SchoolHolidayRules.startOnlyAssumedDays)
        let parts = time.calendar.dateComponents([.year, .month, .day], from: since)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let escapedZone = zone.replacingOccurrences(of: "\"", with: "")
        var components = URLComponents(url: recordsURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "where", value: "zones=\"\(escapedZone)\" and end_date >= \"\(day)\""),
            URLQueryItem(name: "group_by", value: "description,population,start_date,end_date,zones,annee_scolaire"),
            URLQueryItem(name: "order_by", value: "start_date"),
            URLQueryItem(name: "limit", value: "100"),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

enum SchoolHolidayRules {
    private struct Response: Decodable {
        let results: [Record?]

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let lossy = try c.decode([LossyRecord].self, forKey: .results)
            results = lossy.map(\.record)
        }

        enum CodingKeys: String, CodingKey { case results }
    }

    private struct LossyRecord: Decodable {
        let record: Record?

        init(from decoder: any Decoder) throws {
            record = try? Record(from: decoder)
        }
    }

    private struct Record: Decodable {
        let description: String?
        let population: String?
        let startDate: String?
        let endDate: String?
        let zones: String?

        enum CodingKeys: String, CodingKey {
            case description, population, zones
            case startDate = "start_date"
            case endDate = "end_date"
        }
    }

    /// Lit une réponse `records` (avec ou sans `group_by`). Les lignes illisibles sont ignorées, les vacances
    /// des seuls enseignants écartées, les doublons d'académies fusionnés. Dates rapportées à minuit, Paris.
    static func parse(_ data: Data, time: TimeContext) throws -> [SchoolHoliday] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        var seen = Set<String>()
        var holidays: [SchoolHoliday] = []
        for record in response.results.compactMap({ $0 }) {
            guard let rawName = record.description?.nonEmptyTrimmed,
                  let zone = record.zones?.nonEmptyTrimmed,
                  let startInstant = record.startDate.flatMap(parseDate),
                  let endInstant = record.endDate.flatMap(parseDate) else { continue }
            if record.population?.trimmingCharacters(in: .whitespaces) == "Enseignants" { continue }
            let start = time.startOfDay(startInstant)
            var end = time.startOfDay(endInstant)
            var isStartOnly = false
            var hasSyntheticEnd = false
            if end <= start {
                // « Début des Vacances d'Été » et quelques ponts publiés avec une fin égale au début.
                end = time.startOfDay(start, offsetDays: 1)
                hasSyntheticEnd = true
                isStartOnly = rawName.lowercased().hasPrefix("début")
            }
            let holiday = SchoolHoliday(name: displayName(rawName), zone: zone, start: start, end: end,
                                        isStartOnly: isStartOnly, hasSyntheticEnd: hasSyntheticEnd)
            guard seen.insert(holiday.id).inserted else { continue }
            holidays.append(holiday)
        }
        return holidays.sorted { ($0.start, $0.name) < ($1.start, $1.name) }
    }

    /// `2026-12-18T23:00:00+00:00` ou, par tolérance, `2026-12-19`.
    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return TimeContext.paris.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// « Vacances d'Été » devient « Vacances d'été » ; Noël, Toussaint et Ascension gardent leur majuscule.
    /// « Début des Vacances d'Été » devient « Vacances d'été ».
    static func displayName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasPrefix("début des ") {
            name = String(name.dropFirst("début des ".count))
        }
        let properNouns: Set<String> = ["noël", "toussaint", "ascension", "pentecôte", "pâques"]
        func capitalized(_ word: String) -> String { word.prefix(1).uppercased() + word.dropFirst().lowercased() }
        func cased(_ word: String) -> String { properNouns.contains(word.lowercased()) ? capitalized(word) : word.lowercased() }
        let words = name.split(separator: " ", omittingEmptySubsequences: true).enumerated().map { index, word -> String in
            let text = String(word)
            if let apostrophe = text.firstIndex(where: { $0 == "'" || $0 == "\u{2019}" }) {
                let prefix = text[...apostrophe].lowercased()
                return prefix + cased(String(text[text.index(after: apostrophe)...]))
            }
            return index == 0 ? capitalized(text) : cased(text)
        }
        return words.joined(separator: " ")
    }

    /// Durée supposée de vacances dont seul le début est publié (l'été dure environ huit semaines).
    static let startOnlyAssumedDays = 60

    /// Vacances en cours, sinon les prochaines, pour la zone choisie.
    static func status(_ holidays: [SchoolHoliday], zone: String, now: Date, time: TimeContext) -> SchoolHolidayStatus {
        let today = time.startOfDay(now)
        let list = holidays.filter { $0.zone == zone }.sorted { $0.start < $1.start }
        let current = list.first { holiday in
            guard holiday.start <= today else { return false }
            if holiday.isStartOnly { return time.daysBetween(holiday.start, today) < startOnlyAssumedDays }
            return today < holiday.end
        }
        if let current {
            let days = current.hasSyntheticEnd ? nil : time.daysBetween(today, current.end)
            return .inProgress(current, daysUntilReturn: days)
        }
        if let next = list.first(where: { $0.start > today }) {
            return .upcoming(next, daysUntilStart: time.daysBetween(today, next.start))
        }
        return .none
    }

    /// Périodes suivantes, après celle du statut.
    static func following(_ holidays: [SchoolHoliday], zone: String, now: Date, limit: Int, time: TimeContext) -> [SchoolHoliday] {
        let today = time.startOfDay(now)
        let current = status(holidays, zone: zone, now: now, time: time).holiday
        return holidays
            .filter { $0.zone == zone && $0.start > today && $0 != current }
            .sorted { $0.start < $1.start }
            .prefix(limit)
            .map { $0 }
    }
}
