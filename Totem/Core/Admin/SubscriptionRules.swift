import Foundation

/// Une échéance d'abonnement à venir.
struct SubscriptionDue: Identifiable, Equatable, Sendable {
    var subscription: Subscription
    /// Minuit à Paris.
    var date: Date

    var id: String { "\(subscription.id.uuidString)|\(date.timeIntervalSince1970)" }
}

enum SubscriptionRules {
    static let upcomingHorizonDays = 30

    static func monthlyEquivalent(_ subscription: Subscription) -> Double {
        subscription.amount / Double(subscription.months)
    }

    /// Total mensuel équivalent des abonnements actifs : un annuel compte pour un douzième.
    static func monthlyTotal(_ subscriptions: [Subscription]) -> Double {
        subscriptions.filter(\.isActive).reduce(0) { $0 + monthlyEquivalent($1) }
    }

    /// Échéance de rang `index` : l'ancre plus `index` périodes. Le jour du mois de l'ancre est gardé,
    /// ou ramené au dernier jour du mois quand il n'existe pas (31 janvier, 28 février, 31 mars) ;
    /// partir toujours de l'ancre évite que le 31 glisse au 28 pour de bon après février.
    static func occurrence(_ subscription: Subscription, index: Int, time: TimeContext) -> Date {
        let anchor = time.startOfDay(subscription.nextDue)
        guard index > 0 else { return anchor }
        let shifted = time.calendar.date(byAdding: .month, value: index * subscription.months, to: anchor) ?? anchor
        return time.startOfDay(shifted)
    }

    /// Première échéance le jour donné ou après ; l'ancre si elle est encore à venir.
    static func nextDue(_ subscription: Subscription, onOrAfter day: Date, time: TimeContext) -> Date {
        occurrences(subscription, from: day, through: nil, time: time).first ?? time.startOfDay(subscription.nextDue)
    }

    /// Échéances comprises entre deux jours (bornes incluses) ; sans fin, la première seulement.
    static func occurrences(_ subscription: Subscription, from start: Date, through end: Date?, time: TimeContext) -> [Date] {
        let first = time.startOfDay(start)
        let anchor = time.startOfDay(subscription.nextDue)
        var index = 0
        if anchor < first {
            let elapsed = time.calendar.dateComponents([.month], from: anchor, to: first).month ?? 0
            index = max(0, elapsed / subscription.months - 1)
        }
        var dates: [Date] = []
        // Garde-fou : une période d'un mois sur 30 jours donne au plus deux dates.
        for _ in 0..<400 {
            let date = occurrence(subscription, index: index, time: time)
            index += 1
            if date < first { continue }
            guard let end else { return [date] }
            if date > time.startOfDay(end) { break }
            dates.append(date)
        }
        return dates
    }

    /// Échéances des abonnements actifs des `days` prochains jours : aujourd'hui compris, borne de fin exclue.
    /// La fenêtre ne dépasse jamais un mois civil, pour qu'un mensuel n'y figure qu'une fois, même en février.
    static func upcoming(_ subscriptions: [Subscription], now: Date, days: Int = upcomingHorizonDays,
                         time: TimeContext) -> [SubscriptionDue] {
        let today = time.startOfDay(now)
        let oneMonth = time.startOfDay(time.calendar.date(byAdding: .month, value: 1, to: today) ?? today)
        let end = min(time.startOfDay(now, offsetDays: days), oneMonth)
        let lastDay = time.startOfDay(end, offsetDays: -1)
        guard lastDay >= today else { return [] }
        return subscriptions.filter(\.isActive)
            .flatMap { subscription in
                occurrences(subscription, from: today, through: lastDay, time: time)
                    .map { SubscriptionDue(subscription: subscription, date: $0) }
            }
            .sorted { ($0.date, $0.subscription.name) < ($1.date, $1.subscription.name) }
    }
}

extension FrenchFormat {
    /// « 12,99 € », « 1 043 € » sans centimes ronds, espaces insécables.
    func euros(_ amount: Double, alwaysCents: Bool = false) -> String {
        let rounded = (amount * 100).rounded() / 100
        let hasCents = alwaysCents || rounded != rounded.rounded()
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(hasCents ? 2 : 0))
            .grouping(.automatic)
            .locale(Locale(identifier: "fr_FR"))
        let text = rounded.formatted(style).replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
        return "\(text)\u{00A0}€"
    }
}
