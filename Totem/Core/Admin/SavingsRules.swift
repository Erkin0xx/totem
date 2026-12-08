import Foundation

struct SavingsProgress: Equatable, Sendable {
    enum State: Equatable, Sendable {
        case reached
        /// Effort mensuel calculé jusqu'à la date cible.
        case onTrack
        case noDate
        /// Date cible passée sans atteindre le montant.
        case overdue
    }

    var state: State
    /// Part atteinte, de 0 à 1.
    var fraction: Double
    var remaining: Double
    /// Mois entamés jusqu'à la date cible, au moins 1.
    var monthsLeft: Int?
    var monthlyEffort: Double?
}

enum SavingsRules {
    static func progress(_ goal: SavingsGoal, now: Date, time: TimeContext) -> SavingsProgress {
        let remaining = max(0, goal.target - goal.current)
        let fraction = goal.target > 0 ? min(1, max(0, goal.current / goal.target)) : 0
        if goal.target > 0, remaining == 0 {
            return SavingsProgress(state: .reached, fraction: 1, remaining: 0)
        }
        guard let targetDate = goal.targetDate else {
            return SavingsProgress(state: .noDate, fraction: fraction, remaining: remaining)
        }
        let today = time.startOfDay(now)
        let target = time.startOfDay(targetDate)
        guard target >= today else {
            return SavingsProgress(state: .overdue, fraction: fraction, remaining: remaining)
        }
        let months = monthsLeft(from: today, to: target, time: time)
        return SavingsProgress(state: .onTrack, fraction: fraction, remaining: remaining, monthsLeft: months,
                               monthlyEffort: remaining / Double(months))
    }

    /// Mois entamés entre deux jours : du 8 décembre au 8 juin, 6 ; au 30 juin, 7 ; le jour même, 1.
    static func monthsLeft(from today: Date, to target: Date, time: TimeContext) -> Int {
        let parts = time.calendar.dateComponents([.month, .day], from: today, to: target)
        let months = (parts.month ?? 0) + ((parts.day ?? 0) > 0 ? 1 : 0)
        return max(1, months)
    }
}
