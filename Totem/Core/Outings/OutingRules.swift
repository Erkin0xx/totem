import Foundation

/// Agenda OpenAgenda public, republié par Opendatasoft (API Explore v2.1, sans clé, Licence Ouverte).
/// Le jeu « Agenda des manifestations culturelles » de Toulouse Métropole n'est plus mis à jour depuis
/// le 31 décembre 2025 (décision 017).
enum OutingAPI {
    /// Export plutôt que `/records` : celui-ci plafonne à 100 lignes par page, et un week-end chargé en compte
    /// davantage (122 le 11 décembre 2026). Un seul appel, comme avant.
    static let exportURL = URL(string: "https://public.opendatasoft.com/api/explore/v2.1/catalog/datasets/evenements-publics-openagenda/exports/json")!
    static let city = "Toulouse"
    /// Garde-fou de taille : la réponse reste sous le mégaoctet avec les champs choisis.
    static let limit = 400
    static let fields = [
        "uid", "title_fr", "description_fr", "conditions_fr", "keywords_fr", "daterange_fr", "firstdate_begin",
        "lastdate_end", "timings", "location_name", "location_city", "status", "attendancemode", "canonicalurl",
        "age_min", "age_max", "originagenda_title",
    ]

    /// Événements de Toulouse qui touchent le week-end. Les plus récemment commencés d'abord : les séances
    /// uniques passent avant les longues expositions si le week-end dépasse la limite.
    static func request(window: WeekendWindow) -> URLRequest {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let start = formatter.string(from: window.start)
        let end = formatter.string(from: window.end)
        var components = URLComponents(url: exportURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "where", value: "location_city=\"\(city)\" and lastdate_end >= \"\(start)\" and firstdate_begin <= \"\(end)\""),
            URLQueryItem(name: "order_by", value: "firstdate_begin desc"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "select", value: fields.joined(separator: ",")),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

enum OutingRules {
    /// Une lecture réussie par jour au plus, et pas deux tentatives à moins de trois heures.
    static let retryGap: TimeInterval = 3 * 3600
    static let eveningStart = WallClock(hour: 18, minute: 0)
    static let defaultLimit = 6
    static let maxPerCategory = 2

    // MARK: Week-end

    /// Le week-end de la semaine en cours (lundi à dimanche) : le vendredi soir qui vient, ou celui
    /// qu'on vit déjà le samedi et le dimanche.
    static func window(now: Date, time: TimeContext) -> WeekendWindow {
        let monday = time.calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? time.startOfDay(now)
        let friday = time.startOfDay(monday, offsetDays: 4)
        return WeekendWindow(start: time.date(on: friday, at: eveningStart),
                             end: time.startOfDay(friday, offsetDays: 3),
                             key: HouseLogRules.dayKey(friday, time: time))
    }

    static func shouldFetch(cache: OutingCache, window: WeekendWindow, now: Date, time: TimeContext) -> Bool {
        if let lastAttempt = cache.lastAttempt, now >= lastAttempt, now.timeIntervalSince(lastAttempt) < retryGap {
            return false
        }
        guard cache.windowKey == window.key, let fetchedAt = cache.fetchedAt, now >= fetchedAt else { return true }
        return !time.isSameDay(fetchedAt, now)
    }

    /// Lecture seulement quand la page qui porte la carte est regardée : ni écran dédié, ni écran noir
    /// d'absence, ni Bonne nuit.
    static func isWatched(page: Page?, target: Page, hasScreen: Bool, isBlackout: Bool, isGoodNight: Bool,
                          isAbsent: Bool) -> Bool {
        page == target && !hasScreen && !isBlackout && !isGoodNight && !isAbsent
    }

    /// La carte d'accueil ne sert que le vendredi et le samedi.
    static func showsHomeCard(now: Date, time: TimeContext) -> Bool {
        let weekday = time.weekday(of: now)
        return weekday == .friday || weekday == .saturday
    }

    // MARK: Lecture

    private struct Response: Decodable {
        let results: [OutingEvent]

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            results = try c.decode([LossyRecord].self, forKey: .results).compactMap(\.event)
        }

        enum CodingKeys: String, CodingKey { case results }
    }

    private struct LossyRecord: Decodable {
        let event: OutingEvent?

        init(from decoder: any Decoder) throws {
            event = try? Record(from: decoder).event
        }
    }

    private struct Record: Decodable {
        let event: OutingEvent?

        enum CodingKeys: String, CodingKey {
            case uid
            case title = "title_fr"
            case description = "description_fr"
            case conditions = "conditions_fr"
            case keywords = "keywords_fr"
            case firstBegin = "firstdate_begin"
            case lastEnd = "lastdate_end"
            case timings
            case place = "location_name"
            case city = "location_city"
            case status, attendancemode
            case url = "canonicalurl"
            case ageMin = "age_min"
            case ageMax = "age_max"
            case agenda = "originagenda_title"
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let uid = c.value(.uid, default: String?.none) ?? c.value(.uid, default: Int?.none).map(String.init)
            let title = c.value(.title, default: String?.none)?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let uid, let title, !title.isEmpty else {
                event = nil
                return
            }
            let firstStart = c.value(.firstBegin, default: String?.none).flatMap { SupabaseDate.parse($0) }
            let lastEnd = c.value(.lastEnd, default: String?.none).flatMap { SupabaseDate.parse($0) }
            var sessions = OutingRules.sessions(from: c.value(.timings, default: String?.none))
            if sessions.isEmpty, let firstStart, let lastEnd, lastEnd >= firstStart {
                sessions = [OutingSession(start: firstStart, end: lastEnd)]
            }
            let keywords = c.value(.keywords, default: [String]?.none)
                ?? c.value(.keywords, default: String?.none).map { [$0] } ?? []
            event = OutingEvent(
                id: uid, title: title,
                summary: c.value(.description, default: String?.none)?.nonEmptyTrimmed,
                place: c.value(.place, default: String?.none)?.nonEmptyTrimmed,
                city: c.value(.city, default: String?.none)?.nonEmptyTrimmed,
                conditions: c.value(.conditions, default: String?.none)?.nonEmptyTrimmed,
                keywords: keywords.compactMap(\.nonEmptyTrimmed),
                sessions: sessions, firstStart: firstStart, lastEnd: lastEnd,
                url: c.value(.url, default: String?.none).flatMap(URL.init(string:)),
                agenda: c.value(.agenda, default: String?.none)?.nonEmptyTrimmed,
                ageMin: c.value(.ageMin, default: Int?.none), ageMax: c.value(.ageMax, default: Int?.none),
                statusId: OutingRules.labelId(c, .status),
                isOnline: OutingRules.labelId(c, .attendancemode) == 2)
        }
    }

    private struct Labelled: Decodable {
        let id: Int?
    }

    /// `status` et `attendancemode` arrivent en texte JSON (`{"id": 1, "label": ...}`), parfois en objet ou en entier.
    fileprivate static func labelId<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> Int? {
        if let id = c.value(key, default: Int?.none) { return id }
        if let object = c.value(key, default: Labelled?.none) { return object.id }
        guard let text = c.value(key, default: String?.none), let data = text.data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode(Labelled.self, from: data))?.id
    }

    /// `timings` : texte JSON `[{"begin": "2026-12-13T09:30:00+01:00", "end": "..."}]`.
    static func sessions(from timings: String?) -> [OutingSession] {
        struct Timing: Decodable {
            let begin: String?
            let end: String?
        }
        guard let data = timings?.data(using: .utf8),
              let items = try? JSONDecoder().decode([Timing].self, from: data) else { return [] }
        return items.compactMap { item in
            guard let start = item.begin.flatMap({ SupabaseDate.parse($0) }) else { return nil }
            let end = item.end.flatMap { SupabaseDate.parse($0) } ?? start
            return OutingSession(start: start, end: max(start, end))
        }
        .sorted { $0.start < $1.start }
    }

    /// Tableau nu de `/exports/json`, ou objet `{"results": [...]}` de `/records`.
    static func parse(_ data: Data) throws -> [OutingEvent] {
        let decoder = JSONDecoder()
        if let records = try? decoder.decode([LossyRecord].self, from: data) {
            return records.compactMap(\.event)
        }
        return try decoder.decode(Response.self, from: data).results
    }

    /// Garde les seules séances du week-end : une exposition de trois mois pèse alors quelques lignes.
    static func trimmed(_ events: [OutingEvent], to window: WeekendWindow) -> [OutingEvent] {
        events.compactMap { event in
            var copy = event
            copy.sessions = event.sessions.filter { $0.end > window.start && $0.start < window.end }
            return copy.sessions.isEmpty ? nil : copy
        }
    }

    // MARK: Sélection

    private static let excluded = [
        "permanence", "ecrivain public", "aide numerique", "coup de pouce numerique", "declic", "conversation",
        "bavardage", "club de lect", "club manga", "master-class", "masterclass", "aidants", "inclusif",
    ]

    private static let toddler = ["bebe", "0-3", "0-4", "tout-petits", "6 mois", "bouquinent"]

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    static func category(_ event: OutingEvent) -> OutingCategory {
        let text = " " + fold(([event.title] + event.keywords + [event.agenda ?? ""]).joined(separator: " ")) + " "
        func has(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        if has(["cinema", " film", "projection", "documentaire", "court-metrage", "courts en mouvement", " cine"]) { return .cinema }
        if has(["concert", "musique", "musical", "jazz", " rap ", "electro", "metal", " rock", "chant", "chorale",
                "recital", "(live)", " dj ", "orchestre", "symphon", " house"]) { return .concert }
        if has(["spectacle", "theatre", "danse", "cirque", "compagnie", " cie ", "humour", "opera", "marionnette",
                "impro", "comedie"]) { return .show }
        if has(["visite", "balade", "randonnee", "jeu de piste", "parcours"]) { return .visit }
        if has(["exposition", " expo", "expose", "vernissage", "galerie", "musee"]) { return .exhibition }
        if has(["atelier", "lecture", "bebe", "enfant", "jeunesse", "parents", "famille", "ans et +", "p'tits",
                "tout-petits", "conte"]) { return .family }
        return .other
    }

    /// Gratuit seulement si c'est écrit sans prix ni tarif à côté ; « prix libre » n'est pas gratuit.
    static func isFree(_ event: OutingEvent) -> Bool? {
        guard let conditions = event.conditions else { return nil }
        let text = fold(conditions)
        if text.contains("prix libre") || text.contains("€") || text.contains("tarif") || text.contains("eur ") {
            return false
        }
        if text.contains("gratuit") || text.contains("entree libre") || text.contains("acces libre")
            || text.contains("visite libre") {
            return true
        }
        return nil
    }

    static func isExcluded(_ event: OutingEvent) -> Bool {
        guard event.statusId.map({ [1, 2].contains($0) }) ?? true, !event.isOnline else { return true }
        let text = fold(([event.title] + event.keywords).joined(separator: " "))
        return excluded.contains { text.contains($0) }
    }

    static func isOngoing(_ event: OutingEvent) -> Bool {
        guard let first = event.firstStart, let last = event.lastEnd else { return false }
        return last.timeIntervalSince(first) > 4 * 86_400 && event.sessionCount > 3
    }

    static func score(_ event: OutingEvent, category: OutingCategory, isFree: Bool?, ongoing: Bool,
                      sessions: [OutingSession], time: TimeContext) -> Double {
        var score: Double = switch category {
        case .concert, .show: 30
        case .cinema: 22
        case .visit: 18
        case .exhibition: 15
        case .family: 10
        case .other: 5
        }
        if !ongoing { score += 10 }
        if isFree == true { score += 8 }
        if let first = sessions.first, !ongoing, time.wallClock(of: first.start).minutesSinceMidnight >= eveningStart.minutesSinceMidnight,
           time.weekday(of: first.start) != .sunday {
            score += 6
        }
        let title = fold(event.title)
        if (event.ageMax ?? 99) <= 6 || toddler.contains(where: { title.contains($0) }) { score -= 15 }
        return score
    }

    /// Sélection du week-end : séances restantes, sans les services de bibliothèque ni les doublons,
    /// les catégories variées (deux par catégorie au plus en « Tout »), la meilleure note d'abord.
    static func picks(_ events: [OutingEvent], window: WeekendWindow, now: Date, filter: OutingFilter = .all,
                      limit: Int = defaultLimit, time: TimeContext) -> [OutingPick] {
        let from = max(window.start, now)
        var candidates: [OutingPick] = []
        for event in events where !isExcluded(event) {
            let sessions = event.sessions.filter { $0.end > from && $0.start < window.end }
            guard !sessions.isEmpty else { continue }
            let category = category(event)
            let free = isFree(event)
            let ongoing = isOngoing(event)
            let pick = OutingPick(event: event, category: category, isFree: free, sessions: sessions, isOngoing: ongoing,
                                  score: score(event, category: category, isFree: free, ongoing: ongoing,
                                               sessions: sessions, time: time))
            if matches(pick, filter) { candidates.append(pick) }
        }
        candidates.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.sessions[0].start != b.sessions[0].start { return a.sessions[0].start < b.sessions[0].start }
            return a.id < b.id
        }
        var titles: Set<String> = []
        var perCategory: [OutingCategory: Int] = [:]
        var chosen: [OutingPick] = []
        for pick in candidates where chosen.count < limit {
            let title = String(fold(pick.event.title).filter { $0.isLetter || $0.isNumber }.prefix(24))
            guard !titles.contains(title) else { continue }
            if filter == .all, perCategory[pick.category, default: 0] >= maxPerCategory { continue }
            titles.insert(title)
            perCategory[pick.category, default: 0] += 1
            chosen.append(pick)
        }
        return chosen
    }

    private static func matches(_ pick: OutingPick, _ filter: OutingFilter) -> Bool {
        switch filter {
        case .all: true
        case .free: pick.isFree == true
        case .music: pick.category == .concert
        case .stage: pick.category == .show || pick.category == .cinema
        case .exhibitions: pick.category == .exhibition || pick.category == .visit
        case .family: pick.category == .family
        }
    }
}

/// Textes des sorties.
enum OutingFormat {
    /// Mention obligatoire de la Licence Ouverte, avec la date de la dernière lecture.
    static func attribution(updatedAt: Date?, time: TimeContext) -> String {
        let source = "Source : OpenAgenda, Licence Ouverte"
        guard let updatedAt else { return source }
        let format = FrenchFormat(time: time)
        return "\(source), mise à jour le \(format.dayMonth(updatedAt)) à \(format.clock(updatedAt))"
    }

    /// « Du vendredi 11 au dimanche 13 décembre ».
    static func window(_ window: WeekendWindow, time: TimeContext) -> String {
        let format = FrenchFormat(time: time)
        let sunday = time.startOfDay(window.end, offsetDays: -1)
        let friday = time.calendar.component(.day, from: window.start)
        return "Du vendredi \(friday == 1 ? "1er" : String(friday)) au \(format.longDate(sunday).lowercased())"
    }

    /// « Ce soir 20:00 », « Demain 14:30 », « Dim. 17:00 », ou les jours pour une longue période.
    static func when(_ pick: OutingPick, now: Date, time: TimeContext) -> String {
        let format = FrenchFormat(time: time)
        if pick.isOngoing {
            var days: [Weekday] = []
            for session in pick.sessions {
                let day = time.weekday(of: max(session.start, now))
                if !days.contains(day) { days.append(day) }
                let last = time.weekday(of: session.end.addingTimeInterval(-1))
                if session.end.timeIntervalSince(session.start) > 86_400, !days.contains(last) { days.append(last) }
            }
            let weekend: [Weekday] = [.friday, .saturday, .sunday]
            let ordered = weekend.filter(days.contains)
            if ordered.count >= 2, ordered.contains(.saturday), ordered.contains(.sunday) { return "Tout le week-end" }
            return ordered.enumerated().map { $0.offset == 0 ? $0.element.name : $0.element.name.lowercased() }
                .joined(separator: " et ")
        }
        let start = pick.sessions[0].start
        let clock = format.clock(start)
        switch time.daysBetween(now, start) {
        case ...0: return time.wallClock(of: start).minutesSinceMidnight >= OutingRules.eveningStart.minutesSinceMidnight ? "Ce soir \(clock)" : "Aujourd'hui \(clock)"
        case 1: return "Demain \(clock)"
        default: return "\(time.weekday(of: start).shortName) \(clock)"
        }
    }

    /// « Gratuit », « Prix libre », « 12 € », « Dès 12,50 € » ; nil si rien d'exploitable.
    static func price(_ pick: OutingPick) -> String? {
        if pick.isFree == true { return "Gratuit" }
        guard let conditions = pick.event.conditions else { return nil }
        if OutingRules.fold(conditions).contains("prix libre") { return "Prix libre" }
        let regex = /(\d+(?:[.,]\d+)?)\s*€/
        let amounts = conditions.matches(of: regex).compactMap { Double($0.output.1.replacingOccurrences(of: ",", with: ".")) }
        guard let lowest = amounts.min() else { return nil }
        let text = lowest == lowest.rounded()
            ? "\(Int(lowest))\u{00A0}€"
            : FrenchFormat.paris.decimal(lowest, fractionDigits: 2) + "\u{00A0}€"
        let startsAt = OutingRules.fold(conditions).contains("a partir")
        return Set(amounts).count > 1 || startsAt ? "Dès \(text)" : text
    }
}
