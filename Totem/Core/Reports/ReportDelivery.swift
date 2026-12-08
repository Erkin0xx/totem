import Foundation

/// Rapports déjà envoyés à l'iPhone et déjà déposés dans Supabase (fichier `report-ledger`).
struct ReportLedger: Codable, Equatable, Sendable {
    static let limit = 40

    var notified: [String] = []
    var deposited: [String] = []

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notified = c.value(.notified, default: [])
        deposited = c.value(.deposited, default: [])
    }

    mutating func markNotified(_ key: String) {
        Self.append(key, to: &notified)
    }

    mutating func markDeposited(_ key: String) {
        Self.append(key, to: &deposited)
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

    /// Rapports à envoyer maintenant : période finie, 8 h passées, pas encore envoyé, et quelque chose de noté.
    static func dueNotifications(log: HouseLog, ledger: ReportLedger, now: Date, time: TimeContext) -> [HouseReport] {
        ReportKind.allCases.compactMap { kind in
            let period = ReportRules.lastCompleted(kind, now: now, time: time)
            guard !ledger.notified.contains(period.key),
                  now >= time.date(on: period.end, at: sendTime),
                  now < period.end.addingTimeInterval(notifyWindow) else { return nil }
            let report = ReportRules.report(period, log: log, time: time)
            return report.isEmpty ? nil : report
        }
    }

    static func dueDeposits(log: HouseLog, ledger: ReportLedger, now: Date, time: TimeContext) -> [HouseReport] {
        ReportKind.allCases.compactMap { kind in
            let period = ReportRules.lastCompleted(kind, now: now, time: time)
            guard !ledger.deposited.contains(period.key), now < period.end.addingTimeInterval(depositWindow) else { return nil }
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
    struct Totals: Encodable, Equatable, Sendable {
        var loggedDays: Int
        var energyKWh: Double?
        var energyDays: Int
        var presentHours: Double
        var absentHours: Double
        var lightsAwayMinutes: Double
        var recipes: [String]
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
            recipes = Array(totals.recipes.prefix(40))
            timers = totals.timers
            goodNights = totals.goodNights
            fireplaceSessions = totals.fireplaceSessions
            siteIncidents = totals.siteIncidents
            siteDownMinutes = totals.siteDownMinutes.rounded()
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
