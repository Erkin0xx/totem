import Foundation

/// Date importante saisie dans les Réglages : anniversaire de rencontre, fête, rendez-vous unique.
/// Jour civil sans heure ni fuseau, pour qu'un changement d'heure ne la décale jamais.
struct ImportantDate: Identifiable, Hashable, Sendable, Codable {
    static let labelMax = 80
    static let personMax = 60

    var id: UUID
    var label: String
    /// Année d'origine pour une date annuelle (sert à compter les années), année de l'événement sinon.
    var year: Int
    var month: Int
    var day: Int
    var isYearly: Bool
    var person: String?

    init(id: UUID = UUID(), label: String, year: Int, month: Int, day: Int, isYearly: Bool, person: String? = nil) {
        self.id = id
        self.label = label
        self.year = year
        self.month = month
        self.day = day
        self.isYearly = isYearly
        self.person = person
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        year = try c.decode(Int.self, forKey: .year)
        month = try c.decode(Int.self, forKey: .month)
        day = try c.decode(Int.self, forKey: .day)
        isYearly = c.value(.isYearly, default: true)
        person = c.value(.person, default: nil)
    }

    /// Libellé et personne nettoyés et bornés ; nil si le libellé est vide ou si le jour n'existe
    /// pas (le 29 février n'est accepté que pour une date annuelle ou une année bissextile).
    func validated() -> ImportantDate? {
        guard let cleanLabel = label.nonEmptyTrimmed, (1...12).contains(month), (1...31).contains(day),
              (1900...2200).contains(year) else { return nil }
        let checkYear = isYearly && month == 2 && day == 29 ? 2000 : year
        guard ImportantDateRules.isValidDay(year: checkYear, month: month, day: day) else { return nil }
        var copy = self
        copy.label = String(cleanLabel.prefix(Self.labelMax))
        copy.person = person?.nonEmptyTrimmed.map { String($0.prefix(Self.personMax)) }
        return copy
    }
}

/// Fichier local des dates : une date illisible est écartée sans perdre les autres.
struct ImportantDateList: Codable, Equatable, Sendable {
    var dates: [ImportantDate] = []

    init(dates: [ImportantDate] = []) {
        self.dates = dates
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let entries = c.value(.dates, default: [LossyDate]())
        dates = entries.compactMap(\.value)
    }

    private struct LossyDate: Decodable {
        let value: ImportantDate?

        init(from decoder: any Decoder) throws {
            value = (try? ImportantDate(from: decoder))?.validated()
        }
    }
}

/// Prochaine occurrence d'une date importante.
struct UpcomingImportantDate: Identifiable, Hashable, Sendable {
    var date: ImportantDate
    /// Début du jour de l'occurrence, dans le fuseau de la maison.
    var occurrence: Date
    var daysUntil: Int
    /// Années écoulées depuis l'origine d'une date annuelle ; nil la première année et pour une date unique.
    var years: Int?
    /// Identifie l'occurrence : la même date l'année suivante a une autre clé.
    var key: String

    var id: String { key }
}

/// Règles des dates importantes.
///
/// - Une date annuelle revient chaque année ; née un 29 février, elle tombe le 28 février les
///   années non bissextiles (comme les anniversaires des Contacts).
/// - Une date unique n'a qu'une occurrence ; passée, elle disparaît des listes.
/// - Le jour même compte jusqu'à minuit.
/// - Rappel iPhone une fois par occurrence, dans la fenêtre qui s'ouvre 7 jours avant à 9:00 et se
///   ferme au début du jour J. Une date ajoutée moins de 7 jours avant est rappelée aussitôt.
///   Notifications seulement entre 9:00 et 21:00 : hors de cette plage, l'envoi attend.
enum ImportantDateRules {
    static let reminderLeadDays = 7
    static let notifyFrom = WallClock(hour: 9, minute: 0)
    static let notifyUntil = WallClock(hour: 21, minute: 0)
    static let ideaMax = 500

    static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    static func isValidDay(year: Int, month: Int, day: Int) -> Bool {
        guard (1...12).contains(month), day >= 1 else { return false }
        let lengths = [31, isLeap(year) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }

    /// Occurrence d'une date une année donnée, ou nil (date unique d'une autre année).
    static func occurrence(of date: ImportantDate, in year: Int, time: TimeContext) -> Date? {
        guard date.isYearly || date.year == year else { return nil }
        var day = date.day
        if date.isYearly, date.month == 2, date.day == 29, !isLeap(year) { day = 28 }
        guard isValidDay(year: year, month: date.month, day: day),
              let instant = time.calendar.date(from: DateComponents(year: year, month: date.month, day: day)) else { return nil }
        return time.startOfDay(instant)
    }

    /// Première occurrence à partir du jour de `now` (inclus).
    static func next(_ date: ImportantDate, from now: Date, time: TimeContext) -> UpcomingImportantDate? {
        let today = time.startOfDay(now)
        let year = time.calendar.component(.year, from: today)
        // Une date unique n'a que son année, aussi lointaine soit-elle ; une date annuelle tombe
        // cette année ou la suivante.
        let candidates = date.isYearly ? [year, year + 1] : [date.year]
        for candidate in candidates {
            guard let occurrence = occurrence(of: date, in: candidate, time: time), occurrence >= today else { continue }
            let elapsed = candidate - date.year
            return UpcomingImportantDate(date: date, occurrence: occurrence, daysUntil: time.daysBetween(today, occurrence),
                                         years: date.isYearly && elapsed > 0 ? elapsed : nil,
                                         key: key(date.id, occurrence: occurrence, time: time))
        }
        return nil
    }

    /// Prochaines occurrences, de la plus proche à la plus lointaine ; à égalité, par libellé.
    /// `withinDays` : seulement celles des N prochains jours (0 : aujourd'hui seulement).
    static func upcoming(_ dates: [ImportantDate], now: Date, time: TimeContext, withinDays: Int? = nil) -> [UpcomingImportantDate] {
        let french = Locale(identifier: "fr_FR")
        return dates.compactMap { next($0, from: now, time: time) }
            .filter { item in withinDays.map { item.daysUntil <= $0 } ?? true }
            .sorted {
                if $0.occurrence != $1.occurrence { return $0.occurrence < $1.occurrence }
                return $0.date.label.compare($1.date.label, options: [.caseInsensitive], range: nil, locale: french) == .orderedAscending
            }
    }

    /// Ligne des Réglages : toutes les dates, passées comprises, pour pouvoir les corriger ou les supprimer.
    struct Listing: Identifiable, Hashable, Sendable {
        var date: ImportantDate
        /// Nil pour une date unique passée.
        var next: UpcomingImportantDate?

        var id: UUID { date.id }
    }

    /// Dates à venir d'abord, de la plus proche à la plus lointaine, puis les dates passées, la plus récente d'abord.
    static func settingsListing(_ dates: [ImportantDate], now: Date, time: TimeContext) -> [Listing] {
        let coming = upcoming(dates, now: now, time: time).map { Listing(date: $0.date, next: $0) }
        let past = dates.filter { date in !coming.contains { $0.date.id == date.id } }
            .sorted { ($0.year, $0.month, $0.day) > ($1.year, $1.month, $1.day) }
            .map { Listing(date: $0, next: nil) }
        return coming + past
    }

    /// « Dimanche 14 mars, avec Léa, 4 ans · chaque année », « 3 juillet 2025 · passée ».
    static func settingsDetail(_ row: Listing, format: FrenchFormat) -> String {
        if let next = row.next {
            return "\(detail(next, format: format)) · \(row.date.isYearly ? "chaque année" : "une fois")"
        }
        let instant = format.time.calendar.date(from: DateComponents(year: row.date.year, month: row.date.month, day: row.date.day))
        let day = instant.map { format.dayMonth($0) } ?? "\(row.date.day)/\(row.date.month)"
        return "\(day) \(row.date.year) · passée"
    }

    static func key(_ id: UUID, occurrence: Date, time: TimeContext) -> String {
        let parts = time.calendar.dateComponents([.year, .month, .day], from: occurrence)
        return String(format: "%@|%04d-%02d-%02d", id.uuidString, parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Début de la fenêtre de rappel d'une occurrence.
    static func reminderStart(_ item: UpcomingImportantDate, time: TimeContext) -> Date {
        time.date(on: time.startOfDay(item.occurrence, offsetDays: -reminderLeadDays), at: notifyFrom)
    }

    static func canNotify(at now: Date, time: TimeContext) -> Bool {
        let minutes = time.wallClock(of: now).minutesSinceMidnight
        return minutes >= notifyFrom.minutesSinceMidnight && minutes < notifyUntil.minutesSinceMidnight
    }

    /// Occurrences dont la fenêtre de rappel est ouverte et dont le rappel n'est pas déjà parti.
    static func dueReminders(_ dates: [ImportantDate], now: Date, time: TimeContext, notified: Set<String>) -> [UpcomingImportantDate] {
        upcoming(dates, now: now, time: time).filter { item in
            !notified.contains(item.key) && now >= reminderStart(item, time: time) && now < item.occurrence
        }
    }

    // MARK: Textes

    /// « Aujourd'hui », « Demain », « Dans 7 jours ».
    static func countdown(_ item: UpcomingImportantDate) -> String {
        switch item.daysUntil {
        case 0: "Aujourd'hui"
        case 1: "Demain"
        default: "Dans \(item.daysUntil) jours"
        }
    }

    /// « Samedi 14 mars, avec Léa, 3 ans ».
    static func detail(_ item: UpcomingImportantDate, format: FrenchFormat) -> String {
        var parts = [format.longDate(item.occurrence)]
        if let person = item.date.person { parts.append("avec \(person)") }
        if let years = item.years { parts.append(years == 1 ? "1 an" : "\(years) ans") }
        return parts.joined(separator: ", ")
    }

    /// Rappel iPhone, un seul pour toutes les dates dues au même moment.
    static func reminderMessage(_ items: [UpcomingImportantDate], ideaRequested: Bool, format: FrenchFormat) -> PushMessage? {
        guard let first = items.first else { return nil }
        let title: String
        var lines: [String]
        if items.count == 1 {
            title = "\(countdown(first)) : \(first.date.label)"
            lines = [detail(first, format: format) + "."]
        } else {
            title = "\(items.count) dates importantes approchent"
            lines = items.map { "- \(countdown($0)) : \($0.date.label) (\(detail($0, format: format)))" }
        }
        lines.append(ideaRequested
                     ? "Idée demandée à Claude : elle arrivera ici et sur Totem."
                     : "De quoi préparer une attention d'ici là.")
        return PushMessage(title: title, body: lines.joined(separator: "\n"), tags: ["date"], tag: "important-date")
    }

    static func ideaMessage(label: String, idea: String) -> PushMessage {
        PushMessage(title: "Idée pour \(label)", body: idea, tags: ["bulb"], tag: "important-date-idea")
    }

    // MARK: Demande d'idée à Claude

    /// Paramètres de la commande `claude.idea` (docs/commandes-claude.md, « Demandes de Totem »).
    static func ideaRequestParams(_ item: UpcomingImportantDate, format: FrenchFormat) -> [String: JSONValue] {
        let parts = format.time.calendar.dateComponents([.year, .month, .day], from: item.occurrence)
        var params: [String: JSONValue] = [
            "kind": .string("important_date"),
            "label": .string(item.date.label),
            "date": .string(String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)),
            "prompt": .string("Propose une idée concrète (cadeau, sortie ou attention) pour « \(item.date.label) », "
                + "\(detail(item, format: format)). Une ou deux phrases en français."),
        ]
        if let person = item.date.person { params["person"] = .string(person) }
        if let years = item.years { params["years"] = .number(Double(years)) }
        return params
    }

    enum IdeaOutcome: Equatable, Sendable {
        case waiting
        case idea(String)
        /// Refusée, échouée, expirée ou terminée sans texte : plus rien à attendre.
        case closed
    }

    static func ideaOutcome(_ command: RemoteCommand?) -> IdeaOutcome {
        guard let command else { return .waiting }
        switch command.status {
        case .pending: return .waiting
        case .done:
            guard let text = command.result?.nonEmptyTrimmed else { return .closed }
            return .idea(String(text.prefix(ideaMax)))
        case .rejected, .failed, .expired: return .closed
        }
    }
}

/// Suivi persisté des rappels : garantit une seule notification par occurrence, même après un redémarrage.
struct ImportantDateReminderState: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var occurrence: Date
        var label: String
        var notifiedAt: Date?
        var requestId: UUID?
        var requestAttempted = false
        var idea: String?
        var ideaNotified = false
        var requestClosed = false

        init(occurrence: Date, label: String) {
            self.occurrence = occurrence
            self.label = label
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            occurrence = try c.decode(Date.self, forKey: .occurrence)
            label = c.value(.label, default: "")
            notifiedAt = c.value(.notifiedAt, default: nil)
            requestId = c.value(.requestId, default: nil)
            requestAttempted = c.value(.requestAttempted, default: false)
            idea = c.value(.idea, default: nil)
            ideaNotified = c.value(.ideaNotified, default: false)
            requestClosed = c.value(.requestClosed, default: false)
        }

        /// Demande envoyée à Claude, sans réponse ni clôture.
        var isAwaitingIdea: Bool { requestId != nil && idea == nil && !requestClosed }
    }

    /// Par clé d'occurrence (`ImportantDateRules.key`).
    var entries: [String: Entry] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = c.value(.entries, default: [:])
    }

    var notifiedKeys: Set<String> {
        Set(entries.filter { $0.value.notifiedAt != nil }.keys)
    }

    /// Oublie les occurrences passées depuis plus de 30 jours.
    mutating func prune(now: Date) {
        entries = entries.filter { $0.value.occurrence > now.addingTimeInterval(-30 * 86_400) }
    }
}
