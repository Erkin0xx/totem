import Foundation

/// Mesures lues dans Santé, toutes cumulatives (somme sur une période).
enum HealthMetric: String, CaseIterable, Sendable {
    /// Pas (iPhone, montre).
    case steps
    /// Énergie consommée, en kcal : ce que Yazio écrit dans Santé.
    case dietaryEnergy
    /// Énergie active dépensée, en kcal.
    case activeEnergy
}

/// Totaux d'un jour civil à Paris ; nil quand Santé n'a rien pour ce jour.
struct HealthDay: Equatable, Sendable {
    var date: Date
    var steps: Double?
    var consumedKcal: Double?
    var activeKcal: Double?

    func value(_ metric: HealthMetric) -> Double? {
        switch metric {
        case .steps: steps
        case .dietaryEnergy: consumedKcal
        case .activeEnergy: activeKcal
        }
    }
}

/// Jour et semaine en cours (du lundi à aujourd'hui), à Paris.
struct HealthSummary: Equatable, Sendable {
    var days: [HealthDay]
    var updatedAt: Date

    /// Le dernier jour lu, s'il est bien aujourd'hui : après minuit, avant la relecture, la journée
    /// d'hier ne passe pas pour celle du jour.
    func today(now: Date, time: TimeContext) -> HealthDay? {
        guard let last = days.last, time.isSameDay(last.date, now) else { return nil }
        return last
    }

    func weekTotal(_ metric: HealthMetric) -> Double? {
        let values = days.compactMap { $0.value(metric) }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// Moyenne des jours terminés qui ont une valeur : la journée en cours, partielle, la tirerait vers le bas.
    func weekAverage(_ metric: HealthMetric) -> Double? {
        let values = days.dropLast().compactMap { $0.value(metric) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

enum HealthRules {
    /// Lecture locale, sans réseau : toutes les 10 minutes suffisent pour un tableau mural.
    static let refreshInterval: TimeInterval = 600

    /// Jours civils du lundi à aujourd'hui inclus, chacun de minuit à minuit dans le fuseau (23 ou 25 h
    /// aux changements d'heure).
    static func weekDays(now: Date, time: TimeContext) -> [DateInterval] {
        let today = time.startOfDay(now)
        let sinceMonday = time.weekday(of: now).rawValue - Weekday.monday.rawValue
        return (0...sinceMonday).map { offset in
            time.dayInterval(containing: time.startOfDay(today, offsetDays: offset - sinceMonday))
        }
    }

    /// Assemble les totaux lus, dans l'ordre des jours de `weekDays`. Une valeur négative ou non finie
    /// est écartée ; un zéro de Santé reste un zéro.
    static func summary(days: [DateInterval], totals: [HealthMetric: [Double?]], now: Date) -> HealthSummary {
        func value(_ metric: HealthMetric, _ index: Int) -> Double? {
            guard let list = totals[metric], index < list.count, let raw = list[index], raw.isFinite, raw >= 0 else { return nil }
            return raw
        }
        let result = days.enumerated().map { index, interval in
            HealthDay(date: interval.start, steps: value(.steps, index), consumedKcal: value(.dietaryEnergy, index),
                      activeKcal: value(.activeEnergy, index))
        }
        return HealthSummary(days: result, updatedAt: now)
    }

    /// Lecture due : jamais faite, plus vieille que l'intervalle, ou d'un autre jour (minuit passé).
    static func isRefreshDue(lastRead: Date?, now: Date, time: TimeContext, force: Bool) -> Bool {
        guard !force, let lastRead else { return true }
        return now.timeIntervalSince(lastRead) >= refreshInterval || !time.isSameDay(lastRead, now) || now < lastRead
    }
}

/// Ce qui est à l'écran au moment de décider d'une lecture.
struct HealthVisibility: Equatable, Sendable {
    var isAppActive: Bool
    var isPageShown: Bool
    var hasCoveringScreen: Bool
    var isBlackout: Bool
    var isGoodNight: Bool
    var isAbsent: Bool
    var isGuest: Bool
}

enum HealthPolicy {
    /// Pas et calories sont personnels : rien en mode Invité, même si l'écran Invité ne couvrait pas l'accueil.
    static func isShown(isGuest: Bool) -> Bool {
        !isGuest
    }

    /// Lecture seulement quand la carte est vraiment regardée.
    static func shouldRefresh(_ visibility: HealthVisibility) -> Bool {
        isShown(isGuest: visibility.isGuest) && visibility.isAppActive && visibility.isPageShown
            && !visibility.hasCoveringScreen && !visibility.isBlackout && !visibility.isGoodNight && !visibility.isAbsent
    }
}

enum HealthFormat {
    /// « 8 432 pas ».
    static func steps(_ value: Double) -> String {
        "\(NutritionFormat.grouped(Int(jsRound(value))))\u{00A0}pas"
    }

    static func kcal(_ value: Double) -> String {
        NutritionFormat.kcal(Int(jsRound(value)))
    }
}
