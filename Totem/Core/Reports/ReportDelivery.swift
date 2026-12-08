import Foundation

/// Rapports déjà envoyés à l'iPhone et déjà déposés dans Supabase (fichier `report-ledger`), et derniers
/// essais ratés, pour espacer les nouvelles tentatives.
struct ReportLedger: Codable, Equatable, Sendable {
    static let limit = 40

    struct Attempt: Codable, Equatable, Sendable {
        var at: Date
        var count: Int
    }

    var notified: [String] = []
    var deposited: [String] = []
    /// Clé : `notify:<période>` ou `deposit:<période>`.
    var failures: [String: Attempt] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notified = c.value(.notified, default: [])
        deposited = c.value(.deposited, default: [])
        failures = c.value(.failures, default: [:])
    }

    static func notifyKey(_ period: String) -> String { "notify:\(period)" }
    static func depositKey(_ period: String) -> String { "deposit:\(period)" }

    mutating func markNotified(_ key: String) {
        Self.append(key, to: &notified)
        failures[Self.notifyKey(key)] = nil
    }

    mutating func markDeposited(_ key: String) {
        Self.append(key, to: &deposited)
        failures[Self.depositKey(key)] = nil
    }

    mutating func markFailed(_ key: String, at date: Date) {
        failures[key] = Attempt(at: date, count: (failures[key]?.count ?? 0) + 1)
        // Les échecs d'il y a plus d'une fenêtre de dépôt n'ont plus d'objet.
        failures = failures.filter { date.timeIntervalSince($0.value.at) < ReportDeliveryRules.depositWindow * 2 }
    }

    private static func append(_ key: String, to list: inout [String]) {
        guard !list.contains(key) else { return }
        list.append(key)
        if list.count > limit { list.removeFirst(list.count - limit) }
    }
}

enum ReportDeliveryRules {
    /// Lundi matin et 1er du mois, à partir de 8 h.
    static let sendTime = WallClock(hour: 8, minute: 0)
    /// Passé ce délai après la fin de la période, la notification n'a plus de sens.
    static let notifyWindow: TimeInterval = 2 * 86_400
    /// Dépôt pour Claude : une semaine pour rattraper un iPad hors ligne.
    static let depositWindow: TimeInterval = 7 * 86_400
    /// Après un échec : 15 min avant le deuxième essai, puis une heure entre chaque.
    static let firstRetryGap: TimeInterval = 15 * 60
    static let retryGap: TimeInterval = 3600

    static func isWaitingAfterFailure(_ key: String, ledger: ReportLedger, now: Date) -> Bool {
        guard let attempt = ledger.failures[key] else { return false }
        let gap = attempt.count <= 1 ? firstRetryGap : retryGap
        return now.timeIntervalSince(attempt.at) < gap
    }

    /// Rapports à envoyer maintenant : période finie, 8 h passées, pas encore envoyé, et quelque chose de noté.
    static func dueNotifications(log: HouseLog, ledger: ReportLedger, now: Date, time: TimeContext) -> [HouseReport] {
        ReportKind.allCases.compactMap { kind in
            let period = ReportRules.lastCompleted(kind, now: now, time: time)
            guard !ledger.notified.contains(period.key),
                  !isWaitingAfterFailure(ReportLedger.notifyKey(period.key), ledger: ledger, now: now),
                  now >= time.date(on: period.end, at: sendTime),
                  now < period.end.addingTimeInterval(notifyWindow) else { return nil }
            let report = ReportRules.report(period, log: log, time: time)
            return report.isEmpty ? nil : report
        }
    }

    static func dueDeposits(log: HouseLog, ledger: ReportLedger, now: Date, time: TimeContext) -> [HouseReport] {
        ReportKind.allCases.compactMap { kind in
            let period = ReportRules.lastCompleted(kind, now: now, time: time)
            guard !ledger.deposited.contains(period.key),
                  !isWaitingAfterFailure(ReportLedger.depositKey(period.key), ledger: ledger, now: now),
                  now < period.end.addingTimeInterval(depositWindow) else { return nil }
            let report = ReportRules.report(period, log: log, time: time)
            return report.isEmpty ? nil : report
        }
    }

    static func message(_ report: HouseReport, time: TimeContext) -> PushMessage {
        let title: String
        switch report.period.kind {
        case .week:
            title = "Rapport de la semaine"
        case .month:
            title = "Rapport de \(ReportFormat.title(report.period, time: time).lowercased())"
        }
        return PushMessage(title: title, body: report.highlights.joined(separator: " "),
                           tags: ["bar_chart"], tag: "totem-report-\(report.period.kind.rawValue)")
    }
}

/// Ligne déposée dans `public.daily_log` (0001) pour que Claude commente le rapport.
struct ReportDeposit: Encodable, Equatable, Sendable {
    struct Recipe: Encodable, Equatable, Sendable {
        var title: String
        var count: Int
    }

    struct Totals: Encodable, Equatable, Sendable {
        /// `daily_log.payload` est limité à 8192 octets : les recettes distinctes les plus cuisinées seulement.
        static let maxRecipes = 10
        static let maxTitleLength = 80

        var loggedDays: Int
        var energyKWh: Double?
        var energyDays: Int
        var presentHours: Double
        var absentHours: Double
        var lightsAwayMinutes: Double
        var recipes: [Recipe]
        var timers: Int
        var goodNights: Int
        var fireplaceSessions: Int
        var siteIncidents: Int
        var siteDownMinutes: Double

        init(_ totals: ReportTotals) {
            func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
            loggedDays = totals.loggedDays
            energyKWh = totals.energyKWh.map(round1)
            energyDays = totals.energyDays
            presentHours = round1(totals.presentHours)
            absentHours = round1(totals.absentHours)
            lightsAwayMinutes = totals.lightsAwayMinutes.rounded()
            recipes = Self.recipes(totals.recipes)
            timers = totals.timers
            goodNights = totals.goodNights
            fireplaceSessions = totals.fireplaceSessions
            siteIncidents = totals.siteIncidents
            siteDownMinutes = totals.siteDownMinutes.rounded()
        }

        static func recipes(_ titles: [String]) -> [Recipe] {
            var counted: [Recipe] = []
            for title in titles {
                let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTitleLength))
                guard !trimmed.isEmpty else { continue }
                if let index = counted.firstIndex(where: { $0.title == trimmed }) {
                    counted[index].count += 1
                } else {
                    counted.append(Recipe(title: trimmed, count: 1))
                }
            }
            // Tri stable : à égalité, la première cuisinée reste devant.
            return counted.enumerated()
                .sorted { ($0.element.count, -$0.offset) > ($1.element.count, -$1.offset) }
                .prefix(maxRecipes)
                .map(\.element)
        }
    }

    struct Payload: Encodable, Equatable, Sendable {
        var period: String
        var from: String
        var to: String
        var title: String
        var totals: Totals
        var previous: Totals
        var energyChangePercent: Double?
        var highlights: [String]
    }

    /// Dernier jour de la période.
    var day: String
    /// `report.week` ou `report.month`.
    var kind: String
    var payload: Payload
    var source = "totem"

    init(_ report: HouseReport, time: TimeContext) {
        let last = time.startOfDay(report.period.end, offsetDays: -1)
        day = HouseLogRules.dayKey(last, time: time)
        kind = "report.\(report.period.kind.rawValue)"
        payload = Payload(period: report.period.key,
                          from: HouseLogRules.dayKey(report.period.start, time: time),
                          to: day,
                          title: ReportFormat.title(report.period, time: time),
                          totals: Totals(report.totals),
                          previous: Totals(report.previous),
                          energyChangePercent: report.energyChange.map { ($0 * 10).rounded() / 10 },
                          highlights: report.highlights)
    }

    enum CodingKeys: String, CodingKey {
        case day, kind, payload, source
    }
}
