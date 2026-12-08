import Foundation

/// Pont à poser : des jours ouvrés entre deux périodes de repos, dont au moins un jour férié en semaine.
struct Bridge: Identifiable, Hashable, Sendable {
    /// Jours à poser, minuit de chaque jour, dans l'ordre.
    var daysToTake: [Date]
    /// Repos obtenu une fois les jours posés, fin exclusive.
    var span: DateInterval
    var restDays: Int
    /// Jours fériés en semaine compris dans le repos.
    var holidayNames: [String]
    /// Sa copine est libre tous les jours à poser ; nil sans calendrier de sa copine.
    var partnerFree: Bool?

    var id: String { daysToTake.map { String(Int($0.timeIntervalSince1970)) }.joined(separator: "-") }
    var cost: Int { daysToTake.count }
    var ratio: Double { cost == 0 ? 0 : Double(restDays) / Double(cost) }

    /// Jours à poser regroupés en périodes continues : un statut par période.
    func runs(time: TimeContext) -> [DateInterval] {
        var runs: [DateInterval] = []
        for day in daysToTake {
            let next = time.startOfDay(day, offsetDays: 1)
            if let last = runs.last, last.end == day {
                runs[runs.count - 1] = DateInterval(start: last.start, end: next)
            } else {
                runs.append(DateInterval(start: day, end: next))
            }
        }
        return runs
    }
}

/// Règle simple pour dire si sa copine est libre un jour donné, d'après son calendrier partagé.
///
/// Libre : un événement de congé ce jour-là (titre contenant congé, CP, RTT, vacances, repos, off...),
/// ou aucun événement de travail (titre contenant travail, boulot, bureau, garde, astreinte...).
/// Le congé l'emporte sur le travail. Les mots se comparent sans casse ni accents, mot à mot.
enum PartnerAvailability {
    static let leaveWords: Set<String> = [
        "conge", "conges", "cp", "rtt", "vacances", "vacs", "repos", "off", "pont", "ferie", "libre", "recup",
    ]
    static let workWords: Set<String> = [
        "travail", "teletravail", "jtt", "boulot", "bureau", "taf", "garde", "astreinte", "permanence", "work",
    ]

    static func words(_ title: String) -> Set<String> {
        Set(title.matchKey.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    static func isLeave(_ title: String) -> Bool { !words(title).isDisjoint(with: leaveWords) }
    static func isWork(_ title: String) -> Bool { !words(title).isDisjoint(with: workWords) }

    static func isFree(on day: Date, events: [CalendarEvent], time: TimeContext) -> Bool {
        let interval = time.dayInterval(containing: day)
        let sameDay = events.filter { $0.start < interval.end && max($0.end, $0.start.addingTimeInterval(1)) > interval.start }
        if sameDay.contains(where: { isLeave($0.title) }) { return true }
        return !sameDay.contains { isWork($0.title) }
    }
}

/// Données d'entrée du calcul des ponts.
struct BridgeInput: Sendable {
    /// Premier jour étudié (en général demain).
    var start: Date
    var days: Int = BridgeRules.horizonDays
    /// Jours fériés, clé : minuit du jour.
    var holidays: [Date: String]
    /// Jours déjà libres hors week-end et fériés : RTT et CP déjà posés (JTT, le télétravail, est travaillé).
    var daysOff: Set<Date> = []
    /// Événements du calendrier de sa copine ; nil s'il n'est pas choisi.
    var partnerEvents: [CalendarEvent]?
    /// RTT qu'on peut encore poser, par période de référence ; vide si le compteur n'est pas réglé.
    var budgets: [BridgeBudget] = []
}

/// RTT disponibles sur une période : les jours d'un pont tombés dans cette période doivent y tenir.
struct BridgeBudget: Hashable, Sendable {
    var period: DateInterval
    var days: Int

    func allows(_ bridge: Bridge) -> Bool {
        bridge.daysToTake.filter { $0 >= period.start && $0 < period.end }.count <= days
    }
}

/// Ponts rentables sur les 12 prochains mois.
///
/// Le calendrier est découpé en périodes de repos (week-ends, fériés, congés déjà posés). Un candidat comble
/// tous les jours ouvrés entre deux de ces périodes, éventuellement en enjambant les périodes intermédiaires
/// (enchaînements : lundi, mercredi et vendredi d'une semaine à deux fériés). Il est retenu s'il coûte au plus
/// 4 jours, si le repos obtenu contient un férié en semaine, s'il rapporte au moins 2,5 jours de repos par
/// jour posé et si ses jours tiennent dans les RTT disponibles de leur période de référence. Parmi des candidats qui se chevauchent, on garde le plus rentable et, s'il est différent, le plus
/// long. Les ponts où sa copine est libre passent en tête, puis l'ordre chronologique.
enum BridgeRules {
    static let horizonDays = 365
    static let maxDaysToTake = 4
    static let minRatio = 2.5
    static let maxShown = 6

    static func bridges(_ input: BridgeInput, time: TimeContext) -> [Bridge] {
        let all = candidates(input, time: time).filter { bridge in
            input.budgets.allSatisfy { $0.allows(bridge) }
        }
        var kept: [Bridge] = []
        for cluster in clusters(all) {
            let best = cluster.max { rank($0) < rank($1) }
            let longest = cluster.max { ($0.restDays, $0.ratio, -$0.span.start.timeIntervalSince1970)
                < ($1.restDays, $1.ratio, -$1.span.start.timeIntervalSince1970) }
            if let best { kept.append(best) }
            if let longest, let best, longest != best, longest.restDays > best.restDays { kept.append(longest) }
        }
        return kept
            .sorted { lhs, rhs in
                let left = lhs.partnerFree == true ? 0 : 1
                let right = rhs.partnerFree == true ? 0 : 1
                if left != right { return left < right }
                if lhs.span.start != rhs.span.start { return lhs.span.start < rhs.span.start }
                return lhs.cost < rhs.cost
            }
            .prefix(maxShown)
            .map { $0 }
    }

    /// Ordre de préférence dans un groupe : copine libre, rentabilité, durée, puis le plus tôt.
    private static func rank(_ bridge: Bridge) -> (Int, Double, Int, Double) {
        (bridge.partnerFree == true ? 1 : 0, bridge.ratio, bridge.restDays, -bridge.span.start.timeIntervalSince1970)
    }

    /// Tous les candidats rentables, sans filtre de budget.
    static func candidates(_ input: BridgeInput, time: TimeContext) -> [Bridge] {
        let first = time.startOfDay(input.start)
        let days = (0..<max(0, input.days)).map { time.startOfDay(first, offsetDays: $0) }
        guard !days.isEmpty else { return [] }
        let isOff = days.map { day in
            time.weekday(of: day).isWeekend || input.holidays[day] != nil || input.daysOff.contains(day)
        }
        var blocks: [ClosedRange<Int>] = []
        var index = 0
        while index < days.count {
            guard isOff[index] else {
                index += 1
                continue
            }
            let start = index
            while index + 1 < days.count, isOff[index + 1] { index += 1 }
            blocks.append(start...index)
            index += 1
        }

        var result: [Bridge] = []
        for i in blocks.indices {
            for j in (i + 1)..<blocks.count {
                let fill = (blocks[i].upperBound + 1..<blocks[j].lowerBound).filter { !isOff[$0] }
                if fill.count > maxDaysToTake { break }
                let spanRange = blocks[i].lowerBound...blocks[j].upperBound
                let holidayNames = spanRange.compactMap { position -> String? in
                    let day = days[position]
                    guard !time.weekday(of: day).isWeekend else { return nil }
                    return input.holidays[day]
                }
                guard !holidayNames.isEmpty else { continue }
                let restDays = spanRange.count
                guard Double(restDays) / Double(fill.count) >= minRatio else { continue }
                let toTake = fill.map { days[$0] }
                let partnerFree = input.partnerEvents.map { events in
                    toTake.allSatisfy { PartnerAvailability.isFree(on: $0, events: events, time: time) }
                }
                result.append(Bridge(
                    daysToTake: toTake,
                    span: DateInterval(start: days[spanRange.lowerBound],
                                       end: time.startOfDay(days[spanRange.upperBound], offsetDays: 1)),
                    restDays: restDays,
                    holidayNames: holidayNames,
                    partnerFree: partnerFree
                ))
            }
        }
        return result
    }

    /// Groupes de candidats dont les repos se chevauchent.
    private static func clusters(_ bridges: [Bridge]) -> [[Bridge]] {
        var groups: [[Bridge]] = []
        var end = Date.distantPast
        for bridge in bridges.sorted(by: { $0.span.start < $1.span.start }) {
            if bridge.span.start < end, !groups.isEmpty {
                groups[groups.count - 1].append(bridge)
                end = max(end, bridge.span.end)
            } else {
                groups.append([bridge])
                end = bridge.span.end
            }
        }
        return groups
    }

    // MARK: Textes

    /// « Vendredi 14 mai », « Du 28 au 31 décembre », « Lundi 11 mai et du 13 au 15 mai ».
    static func daysText(_ bridge: Bridge, format: FrenchFormat) -> String {
        let parts = bridge.runs(time: format.time).map { runText($0, format: format) }
        let text: String
        if parts.count <= 1 {
            text = parts.first ?? ""
        } else {
            text = parts.dropLast().joined(separator: ", ") + " et " + (parts.last ?? "")
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func runText(_ run: DateInterval, format: FrenchFormat) -> String {
        let time = format.time
        let last = time.startOfDay(run.end, offsetDays: -1)
        guard last > run.start else { return format.longDate(run.start).lowercased() }
        let sameMonth = time.calendar.component(.month, from: run.start) == time.calendar.component(.month, from: last)
        let firstDay = time.calendar.component(.day, from: run.start)
        let from = sameMonth ? (firstDay == 1 ? "1er" : "\(firstDay)") : format.dayMonth(run.start)
        return "du \(from) au \(format.dayMonth(last))"
    }

    /// « 4 jours de repos pour 1 RTT ».
    static func gainText(_ bridge: Bridge) -> String {
        "\(bridge.restDays) jours de repos pour \(bridge.cost) RTT"
    }

    /// « Ascension », « Jour de Noël et 1er janvier ».
    static func holidaysText(_ bridge: Bridge) -> String {
        var seen = Set<String>()
        let names = bridge.holidayNames.filter { seen.insert($0).inserted }
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " et " + (names.last ?? "")
    }

    /// Question de la confirmation : « Poser 1 RTT le vendredi 14 mai ? ».
    static func confirmationText(_ bridge: Bridge, format: FrenchFormat) -> String {
        let days = daysText(bridge, format: format)
        let lowered = days.prefix(1).lowercased() + days.dropFirst()
        let preposition = bridge.cost == 1 ? "le " : ""
        return "Poser \(bridge.cost) RTT \(preposition)\(lowered) ?"
    }
}
