import Foundation

/// Alarmes de l'iPhone déclarées dans Totem et réveil habituel par jour de semaine (décision 026).
/// Erki crée une fois dans l'app Horloge une alarme par heure, nommée « Totem 7:15 » ; Totem n'en garde
/// que l'heure, le libellé s'en déduit.
struct WakeAlarmSettings: Codable, Equatable, Sendable {
    /// Heures déclarées, triées, sans doublon, `WakeAlarmRules.maxAlarms` au plus.
    private(set) var alarms: [WallClock] = []
    /// Réveil habituel, clé `Weekday.rawValue` (1 lundi à 7 dimanche). Absent : pas de réveil ce jour-là.
    private(set) var usual: [Int: WallClock] = [:]

    init() {}

    init(alarms: [WallClock], usual: [Weekday: WallClock] = [:]) {
        self.alarms = WakeAlarmRules.normalized(alarms)
        for (weekday, time) in usual { setUsual(time, for: weekday) }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stored: [LossyElement<WallClock>] = c.value(.alarms, default: [])
        alarms = WakeAlarmRules.normalized(stored.compactMap(\.value))
        let storedUsual: [Int: WallClock] = c.value(.usual, default: [:])
        usual = storedUsual.filter { Weekday(rawValue: $0.key) != nil && alarms.contains($0.value) }
    }

    var isEmpty: Bool { alarms.isEmpty }

    func usual(for weekday: Weekday) -> WallClock? { usual[weekday.rawValue] }

    /// Seule une alarme déclarée peut servir de réveil habituel.
    mutating func setUsual(_ time: WallClock?, for weekday: Weekday) {
        if let time, alarms.contains(time) {
            usual[weekday.rawValue] = time
        } else {
            usual.removeValue(forKey: weekday.rawValue)
        }
    }

    /// Faux si l'heure est déjà déclarée, hors bornes, ou si la liste est pleine.
    @discardableResult
    mutating func add(_ time: WallClock) -> Bool {
        guard WakeAlarmRules.isValid(time), !alarms.contains(time), alarms.count < WakeAlarmRules.maxAlarms else {
            return false
        }
        alarms = WakeAlarmRules.normalized(alarms + [time])
        return true
    }

    /// Retire l'alarme et le réveil habituel qui s'en servait.
    mutating func remove(_ time: WallClock) {
        alarms.removeAll { $0 == time }
        usual = usual.filter { $0.value != time }
    }

    /// Exemple réaliste pour la démo : semaine au bureau à 7:15, mercredi plus tard, week-end sans réveil.
    static let demo = WakeAlarmSettings(
        alarms: [WallClock(hour: 6, minute: 45), WallClock(hour: 7, minute: 15), WallClock(hour: 7, minute: 30),
                 WallClock(hour: 8, minute: 0), WallClock(hour: 9, minute: 0)],
        usual: [.monday: WallClock(hour: 7, minute: 15), .tuesday: WallClock(hour: 7, minute: 15),
                .wednesday: WallClock(hour: 7, minute: 30), .thursday: WallClock(hour: 7, minute: 15),
                .friday: WallClock(hour: 7, minute: 15)]
    )
}

/// Pourquoi aucun réveil n'est proposé par défaut.
enum WakeDayOff: Hashable, Sendable {
    case status(DayStatusKind)
    case holiday(String)

    /// Valeur de la colonne `reason` : « RTT », « Jour de Noël ».
    var reason: String {
        switch self {
        case .status(let kind): kind.title
        case .holiday(let name): name
        }
    }
}

/// Ce que Totem sait du jour visé, rassemblé par le contrôleur à partir des services (agenda, fériés).
struct WakeDayFacts: Hashable, Sendable {
    var day: Date
    /// Statut posé ce jour-là (RTT, CP, JTT, Limoges), d'après `DayStatusRules.status(on:)`.
    var status: DayStatusKind?
    /// Nom du jour férié, d'après le service des fériés.
    var holiday: String?
    /// Faux sans accès à l'agenda : un RTT ne se voit pas, le réveil habituel s'applique.
    var calendarReadable = true
}

/// Choix des alarmes d'un matin.
struct WakeAlarmChoice: Hashable, Sendable {
    /// Minuit à Paris du jour du réveil.
    var day: Date
    /// Alarmes déclarées au moment du choix.
    var alarms: [WallClock]
    /// Alarmes à activer, prises dans `alarms`.
    var enabled: Set<WallClock>
    /// Vrai pour le choix posé par Totem, faux dès qu'Erki a choisi.
    var isDefault: Bool
    /// Raison d'un défaut sans réveil.
    var reason: String?

    var enabledSorted: [WallClock] { alarms.filter { enabled.contains($0) } }
}

/// Règles des réveils de demain : jour visé, choix par défaut, textes et message vers l'iPhone. Pures, horloge
/// et fuseau injectés.
enum WakeAlarmRules {
    static let maxAlarms = 12
    /// Avant 4 h du matin, le prochain réveil est celui du jour même : à 0 h 30, « demain » reste le matin
    /// qui vient. Même borne dans la RPC `get_wake_alarms` (migration 0006).
    static let cutoffHour = 4
    static let labelPrefix = "Totem "

    static func isValid(_ time: WallClock) -> Bool {
        (0...23).contains(time.hour) && (0...59).contains(time.minute)
    }

    /// Heure proposée pour une nouvelle alarme : 7:00, ou le premier quart d'heure libre après, plutôt que l'heure
    /// à laquelle Erki ouvre les Réglages (souvent le soir).
    static func suggestedNewAlarm(existing: [WallClock]) -> WallClock {
        let taken = Set(existing)
        let start = WallClock(hour: 7, minute: 0)
        for step in 0..<(17 * 4) {
            let minutes = start.minutesSinceMidnight + step * 15
            let candidate = WallClock(hour: minutes / 60, minute: minutes % 60)
            if !taken.contains(candidate) { return candidate }
        }
        return start
    }

    static func normalized(_ alarms: [WallClock]) -> [WallClock] {
        Array(Set(alarms.filter(isValid))).sorted { $0.minutesSinceMidnight < $1.minutesSinceMidnight }
            .prefix(maxAlarms).map { $0 }
    }

    /// « 7:15 », « 0:05 » : heure sans zéro devant, comme l'horloge de Totem.
    static func timeText(_ time: WallClock) -> String {
        "\(time.hour):\(String(format: "%02d", time.minute))"
    }

    /// Libellé de l'alarme dans l'app Horloge : « Totem 7:15 ».
    static func label(_ time: WallClock) -> String {
        labelPrefix + timeText(time)
    }

    /// Relit « Totem 7:15 » ; nil pour tout autre libellé.
    static func time(fromLabel label: String) -> WallClock? {
        guard label.hasPrefix(labelPrefix) else { return nil }
        let parts = label.dropFirst(labelPrefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              !(parts[0].count == 2 && parts[0].first == "0"),
              let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        let time = WallClock(hour: hour, minute: minute)
        return isValid(time) ? time : nil
    }

    /// Jour du prochain réveil : demain, ou aujourd'hui avant `cutoffHour` heures.
    static func targetDay(now: Date, time: TimeContext) -> Date {
        let today = time.startOfDay(now)
        return time.wallClock(of: now).hour < cutoffHour ? today : time.startOfDay(today, offsetDays: 1)
    }

    /// Jour sans réveil : statut RTT, CP ou Limoges, ou jour férié, même un week-end. JTT (télétravail) garde
    /// son réveil habituel. Sans agenda lisible, seul le férié compte.
    static func dayOff(_ facts: WakeDayFacts) -> WakeDayOff? {
        if facts.calendarReadable, let status = facts.status, status != .jtt { return .status(status) }
        if let holiday = facts.holiday?.nonEmptyTrimmed { return .holiday(holiday) }
        return nil
    }

    /// Choix par défaut : aucune alarme un jour sans réveil, sinon le réveil habituel du jour de semaine s'il
    /// est encore déclaré, sinon aucune.
    static func defaultChoice(_ facts: WakeDayFacts, settings: WakeAlarmSettings, time: TimeContext) -> WakeAlarmChoice {
        let day = time.startOfDay(facts.day)
        let off = dayOff(facts)
        var enabled: Set<WallClock> = []
        if off == nil, let usual = settings.usual(for: time.weekday(of: day)), settings.alarms.contains(usual) {
            enabled = [usual]
        }
        return WakeAlarmChoice(day: day, alarms: settings.alarms, enabled: enabled, isDefault: true, reason: off?.reason)
    }

    /// Choix à montrer : celui d'Erki s'il existe pour ce jour (ramené aux alarmes encore déclarées), sinon le
    /// défaut recalculé, qui suit l'agenda même si un ancien défaut est enregistré.
    static func effectiveChoice(stored: WakeAlarmChoice?, defaultChoice: WakeAlarmChoice) -> WakeAlarmChoice {
        guard let stored, !stored.isDefault, stored.day == defaultChoice.day else { return defaultChoice }
        let alarms = defaultChoice.alarms
        return WakeAlarmChoice(day: stored.day, alarms: alarms, enabled: stored.enabled.intersection(alarms),
                               isDefault: false, reason: defaultChoice.reason)
    }

    /// Choix enregistré depuis l'écran : un choix égal au défaut reste un défaut, que Totem pourra encore suivre
    /// (RTT posé plus tard) ; tout autre choix est celui d'Erki, jamais réécrit.
    static func savedChoice(_ enabled: Set<WallClock>, defaultChoice: WakeAlarmChoice) -> WakeAlarmChoice {
        let kept = enabled.intersection(defaultChoice.alarms)
        return WakeAlarmChoice(day: defaultChoice.day, alarms: defaultChoice.alarms, enabled: kept,
                               isDefault: kept == defaultChoice.enabled, reason: defaultChoice.reason)
    }

    /// Faut-il réécrire le défaut ? Jamais par-dessus un choix d'Erki ; sinon seulement s'il a changé.
    static func needsDefaultWrite(stored: WakeAlarmChoice?, defaultChoice: WakeAlarmChoice) -> Bool {
        guard let stored, stored.day == defaultChoice.day else { return true }
        guard stored.isDefault else { return false }
        return stored.alarms != defaultChoice.alarms || stored.enabled != defaultChoice.enabled
            || stored.reason != defaultChoice.reason
    }

    // MARK: Textes

    /// « Demain », ou « Aujourd'hui » pour un réveil choisi après minuit.
    static func relativeDay(_ day: Date, now: Date, time: TimeContext) -> String {
        time.isSameDay(day, now) ? "Aujourd'hui" : "Demain"
    }

    /// « Demain : RTT », « Demain : Jour de Noël » ; nil un jour ordinaire.
    static func reasonText(_ choice: WakeAlarmChoice, now: Date, time: TimeContext) -> String? {
        choice.reason.map { "\(relativeDay(choice.day, now: now, time: time)) : \($0)" }
    }

    /// « 7:15 », « 7:15 et 8:00 », « 6:45, 7:15 et 8:00 », « Aucun réveil ».
    static func summary(_ choice: WakeAlarmChoice) -> String {
        let times = choice.enabledSorted.map(timeText)
        guard let last = times.last else { return "Aucun réveil" }
        guard times.count > 1 else { return last }
        return times.dropLast().joined(separator: ", ") + " et " + last
    }

    // MARK: Notification

    static let pushTag = "reveils"
    static let pushTitle = "Réveils de demain"

    /// Notification envoyée quand Erki change le choix : la PWA s'ouvre sur le message et propose d'exécuter
    /// le raccourci, qui lit le choix dans Supabase. Le message ne porte aucun jeton.
    static func message(_ choice: WakeAlarmChoice, shortcutName: String, format: FrenchFormat) -> PushMessage {
        let body = "\(format.longDate(choice.day)) : \(summary(choice)). Touche pour régler les alarmes de l'iPhone."
        let action = NotificationMessages.shortcutURL(named: shortcutName).map {
            PushAction(label: "Régler les alarmes", url: $0)
        }
        return PushMessage(title: pushTitle, body: body, tags: ["alarm_clock"], actions: action.map { [$0] } ?? [],
                           tag: pushTag)
    }
}

/// Ligne de `wake_alarm_choices` (migration 0006).
struct WakeAlarmChoiceRow: Codable, Equatable, Sendable {
    var day: String
    var labels: [String]
    var enabled: [String]
    var isDefault: Bool
    var reason: String?

    enum CodingKeys: String, CodingKey {
        case day, labels, enabled, reason
        case isDefault = "is_default"
    }

    init(_ choice: WakeAlarmChoice, time: TimeContext) {
        day = HouseLogRules.dayKey(choice.day, time: time)
        labels = choice.alarms.map(WakeAlarmRules.label)
        enabled = choice.enabledSorted.map(WakeAlarmRules.label)
        isDefault = choice.isDefault
        reason = choice.reason?.nonEmptyTrimmed.map { String($0.prefix(80)) }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        labels = c.value(.labels, default: [])
        enabled = c.value(.enabled, default: [])
        isDefault = c.value(.isDefault, default: true)
        reason = c.value(.reason, default: nil)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(day, forKey: .day)
        try c.encode(labels, forKey: .labels)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(isDefault, forKey: .isDefault)
        // Toujours écrit, null compris : un upsert doit effacer une ancienne raison.
        try c.encode(reason, forKey: .reason)
    }

    /// Nil si le jour est illisible. Les libellés inconnus sont écartés.
    func model(time: TimeContext) -> WakeAlarmChoice? {
        guard let date = HouseLogRules.day(fromKey: day, time: time) else { return nil }
        let alarms = WakeAlarmRules.normalized(labels.compactMap(WakeAlarmRules.time(fromLabel:)))
        let enabled = Set(enabled.compactMap(WakeAlarmRules.time(fromLabel:))).intersection(alarms)
        return WakeAlarmChoice(day: time.startOfDay(date), alarms: alarms, enabled: enabled, isDefault: isDefault,
                               reason: reason?.nonEmptyTrimmed)
    }
}
