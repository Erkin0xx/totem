import Foundation

enum ReportKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case week, month

    var id: String { rawValue }

    var label: String {
        switch self {
        case .week: "Semaine"
        case .month: "Mois"
        }
    }

    /// « la semaine précédente », « le mois précédent ».
    var previousLabel: String {
        switch self {
        case .week: "la semaine précédente"
        case .month: "le mois précédent"
        }
    }
}

/// Semaine du lundi 0 h au lundi suivant, ou mois civil, à l'heure de Paris.
struct ReportPeriod: Hashable, Sendable {
    var kind: ReportKind
    var start: Date
    /// Exclu : lundi ou 1er du mois suivant, minuit.
    var end: Date
    /// « week-2026-11-30 », « month-2026-11 ».
    var key: String
}

/// Totaux d'une période. Les durées sont en heures ou en minutes, prêtes à afficher.
struct ReportTotals: Equatable, Sendable {
    /// Jours civils de la période.
    var calendarDays = 0
    /// Jours où Totem a noté quelque chose.
    var loggedDays = 0
    var energyKWh: Double?
    var energyDays = 0
    var presentHours: Double = 0
    var absentHours: Double = 0
    var lightsAwayMinutes: Double = 0
    var recipes: [String] = []
    var timers = 0
    var goodNights = 0
    var fireplaceSessions = 0
    var siteIncidents = 0
    var siteDownMinutes: Double = 0

    /// Moyenne journalière, seule comparable entre deux périodes inégalement couvertes.
    var energyPerDay: Double? {
        guard let energyKWh, energyDays > 0 else { return nil }
        return energyKWh / Double(energyDays)
    }
}

struct HouseReport: Equatable, Sendable {
    var period: ReportPeriod
    var totals: ReportTotals
    var previous: ReportTotals
    /// Variation de la consommation journalière moyenne, en pourcentage ; nil si pas assez de jours.
    var energyChange: Double?
    /// Deux ou trois phrases simples, les plus marquantes d'abord.
    var highlights: [String]

    var isEmpty: Bool { totals.loggedDays == 0 }
}

enum ReportRules {
    /// Jours de consommation connus pour comparer deux périodes.
    static func minimumEnergyDays(_ kind: ReportKind) -> Int {
        kind == .week ? 4 : 15
    }

    /// Jours notés dans le journal pour comparer deux périodes : une semaine de deux jours (iPad éteint,
    /// premier lancement) contre une semaine pleine ne dit rien.
    static func minimumLoggedDays(_ kind: ReportKind) -> Int {
        kind == .week ? 4 : 15
    }

    static func canCompare(_ totals: ReportTotals, previous: ReportTotals, kind: ReportKind) -> Bool {
        let minimum = minimumLoggedDays(kind)
        return totals.loggedDays >= minimum && previous.loggedDays >= minimum
    }

    static let maxHighlights = 3

    // MARK: Périodes

    static func period(_ kind: ReportKind, containing date: Date, time: TimeContext) -> ReportPeriod {
        let component: Calendar.Component = kind == .week ? .weekOfYear : .month
        let interval = time.calendar.dateInterval(of: component, for: date)
            ?? DateInterval(start: time.startOfDay(date), end: time.startOfDay(date, offsetDays: 1))
        let parts = time.calendar.dateComponents([.year, .month, .day], from: interval.start)
        let key = kind == .week
            ? String(format: "week-%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            : String(format: "month-%04d-%02d", parts.year ?? 0, parts.month ?? 0)
        return ReportPeriod(kind: kind, start: interval.start, end: interval.end, key: key)
    }

    static func previous(_ period: ReportPeriod, time: TimeContext) -> ReportPeriod {
        self.period(period.kind, containing: period.start.addingTimeInterval(-1), time: time)
    }

    /// Dernière période terminée : la semaine dernière, le mois dernier.
    static func lastCompleted(_ kind: ReportKind, now: Date, time: TimeContext) -> ReportPeriod {
        previous(period(kind, containing: now, time: time), time: time)
    }

    static func dayKeys(in period: ReportPeriod, time: TimeContext) -> [String] {
        var keys: [String] = []
        var day = period.start
        while day < period.end {
            keys.append(HouseLogRules.dayKey(day, time: time))
            day = time.startOfDay(day, offsetDays: 1)
        }
        return keys
    }

    // MARK: Totaux

    static func totals(_ log: HouseLog, in period: ReportPeriod, time: TimeContext) -> ReportTotals {
        var totals = ReportTotals()
        var energy: Double = 0
        for key in dayKeys(in: period, time: time) {
            totals.calendarDays += 1
            guard let day = log.days[key] else { continue }
            totals.loggedDays += 1
            if let kWh = day.energyKWh {
                energy += kWh
                totals.energyDays += 1
            }
            totals.presentHours += day.presentSeconds / 3600
            totals.absentHours += day.absentSeconds / 3600
            totals.lightsAwayMinutes += day.lightsAwaySeconds / 60
            totals.recipes += day.recipes
            totals.timers += day.timers
            totals.goodNights += day.goodNights
            totals.fireplaceSessions += day.fireplaceSessions
            totals.siteIncidents += day.siteIncidents
            totals.siteDownMinutes += day.siteDownSeconds / 60
        }
        totals.energyKWh = totals.energyDays > 0 ? energy : nil
        return totals
    }

    static func energyChange(_ totals: ReportTotals, previous: ReportTotals, kind: ReportKind) -> Double? {
        let minimum = minimumEnergyDays(kind)
        guard canCompare(totals, previous: previous, kind: kind),
              totals.energyDays >= minimum, previous.energyDays >= minimum,
              let now = totals.energyPerDay, let before = previous.energyPerDay, before > 0 else { return nil }
        return (now - before) / before * 100
    }

    /// Rapport de la période (par défaut la dernière terminée), comparé à la précédente.
    static func report(_ period: ReportPeriod, log: HouseLog, time: TimeContext) -> HouseReport {
        let current = totals(log, in: period, time: time)
        let before = totals(log, in: previous(period, time: time), time: time)
        let change = energyChange(current, previous: before, kind: period.kind)
        return HouseReport(period: period, totals: current, previous: before, energyChange: change,
                           highlights: highlights(current, previous: before, energyChange: change, kind: period.kind))
    }

    static func lastReport(_ kind: ReportKind, log: HouseLog, now: Date, time: TimeContext) -> HouseReport {
        report(lastCompleted(kind, now: now, time: time), log: log, time: time)
    }

    // MARK: Faits marquants

    /// Les faits les plus parlants, du plus important au moins important, trois au plus.
    static func highlights(_ totals: ReportTotals, previous: ReportTotals, energyChange: Double?,
                           kind: ReportKind) -> [String] {
        guard totals.loggedDays > 0 else { return [] }
        let format = FrenchFormat.paris
        var candidates: [(weight: Double, text: String)] = []

        if totals.siteIncidents > 0 {
            let sites = totals.siteIncidents == 1 ? "Un site est tombé" : "\(totals.siteIncidents) chutes de site"
            candidates.append((60, "\(sites), \(ReportFormat.duration(minutes: totals.siteDownMinutes)) d'indisponibilité au total."))
        }
        if totals.lightsAwayMinutes >= 15 {
            candidates.append((50, "Des lampes sont restées allumées \(ReportFormat.duration(minutes: totals.lightsAwayMinutes)) en votre absence."))
        }
        if let kWh = totals.energyKWh {
            let amount = "\(format.decimal(kWh, fractionDigits: 0)) kWh"
            if let change = energyChange, abs(change) >= 5 {
                let direction = change < 0 ? "de moins" : "de plus"
                candidates.append((min(45, 20 + abs(change)),
                                   "Électricité : \(amount), \(format.percent(abs(change))) \(direction) que \(kind.previousLabel)."))
            } else if energyChange != nil {
                candidates.append((12, "Électricité : \(amount), comme \(kind.previousLabel)."))
            } else {
                candidates.append((6, "Électricité : \(amount) relevés."))
            }
        }
        if !totals.recipes.isEmpty {
            let count = totals.recipes.count
            var text = count == 1 ? "Une recette cuisinée" : "\(count) recettes cuisinées"
            if let favorite = mostFrequent(totals.recipes) { text += count == 1 ? " : \(favorite)" : ", dont \(favorite)" }
            if totals.timers > 0 { text += ", \(totals.timers) minuteur\(totals.timers > 1 ? "s" : "")" }
            candidates.append((15 + Double(min(count, 10)), text + "."))
        } else if totals.timers > 0 {
            candidates.append((8, "\(totals.timers) minuteur\(totals.timers > 1 ? "s" : "") en cuisine."))
        }
        let absenceDelta = totals.absentHours - previous.absentHours
        if canCompare(totals, previous: previous, kind: kind), abs(absenceDelta) >= (kind == .week ? 10 : 30) {
            candidates.append((14, "Maison vide \(ReportFormat.hours(totals.absentHours)), contre \(ReportFormat.hours(previous.absentHours)) \(kind.previousLabel)."))
        } else if totals.absentHours >= 4, totals.lightsAwayMinutes < 1 {
            candidates.append((9, "Aucune lampe oubliée pendant vos absences."))
        }
        if totals.fireplaceSessions > 0 {
            let text = totals.fireplaceSessions == 1 ? "Une soirée au coin du feu." : "\(totals.fireplaceSessions) soirées au coin du feu."
            candidates.append((10, text))
        }
        if totals.goodNights > 0 {
            let nights = "\(totals.goodNights) soir\(totals.goodNights > 1 ? "s" : "")"
            candidates.append((4, "Bonne nuit lancé \(nights) sur \(totals.calendarDays)."))
        }

        let chosen = candidates.enumerated()
            .sorted { $0.element.weight != $1.element.weight ? $0.element.weight > $1.element.weight : $0.offset < $1.offset }
            .prefix(maxHighlights)
            .map(\.element.text)
        return chosen.isEmpty ? [kind == .week ? "Semaine calme, rien de marquant." : "Mois calme, rien de marquant."] : chosen
    }

    /// Recette la plus souvent cuisinée ; à égalité, la première.
    static func mostFrequent(_ titles: [String]) -> String? {
        var counts: [String: Int] = [:]
        for title in titles { counts[title, default: 0] += 1 }
        return titles.first { counts[$0] == counts.values.max() }
    }
}

/// Textes du rapport.
enum ReportFormat {
    /// « 25 min », « 1 h 20 », « 3 h », « 42 h » (sans minutes au-delà de 10 heures).
    static func duration(minutes: Double) -> String {
        let total = Int(minutes.rounded())
        if total < 60 { return "\(max(total, 0)) min" }
        let hours = total / 60
        let rest = total % 60
        if hours >= 10 || rest == 0 { return "\(Int((minutes / 60).rounded())) h" }
        return "\(hours) h \(String(format: "%02d", rest))"
    }

    static func hours(_ hours: Double) -> String {
        duration(minutes: hours * 60)
    }

    /// « Du lundi 30 novembre au dimanche 6 décembre », « Novembre 2026 ».
    static func title(_ period: ReportPeriod, time: TimeContext) -> String {
        let format = FrenchFormat(time: time)
        switch period.kind {
        case .week:
            let last = time.startOfDay(period.end, offsetDays: -1)
            return "Du \(format.longDate(period.start).lowercased()) au \(format.longDate(last).lowercased())"
        case .month:
            let parts = time.calendar.dateComponents([.year, .month], from: period.start)
            let month = time.calendar.standaloneMonthSymbols[(parts.month ?? 1) - 1]
            return "\(month.prefix(1).uppercased())\(month.dropFirst()) \(parts.year ?? 0)"
        }
    }

    /// « -12 % », « +4 % » ; nil sans comparaison.
    static func change(_ percent: Double?) -> String? {
        guard let percent else { return nil }
        let rounded = Int(jsRound(percent))
        return "\(rounded > 0 ? "+" : rounded < 0 ? "-" : "")\(abs(rounded))\u{00A0}%"
    }
}
