import Foundation

/// Ce qui empêche la Veille de s'afficher.
struct StandbyBlockers: Equatable, Sendable {
    var isTimerRinging = false
    var isCooking = false
    var isGuestMode = false
    var isGoodNight = false
    var isBlackout = false
    var isStandbyShown = false
    /// La cheminée est un écran d'ambiance : elle reste affichée sans qu'on la touche.
    var isFireplace = false

    var any: Bool {
        isTimerRinging || isCooking || isGuestMode || isGoodNight || isBlackout || isStandbyShown || isFireplace
    }
}

enum StandbyRules {
    /// La Veille s'ouvre après `afterMinutes` sans interaction ; 0 ou moins : jamais.
    static func shouldEnter(now: Date, lastInteraction: Date, afterMinutes: Int, blockers: StandbyBlockers) -> Bool {
        guard afterMinutes > 0, !blockers.any else { return false }
        return now.timeIntervalSince(lastInteraction) >= TimeInterval(afterMinutes) * 60
    }

    /// Prochain rendez-vous à afficher : en cours ou à venir, journées entières après les
    /// rendez-vous horaires du jour.
    static func nextEvent(_ events: [CalendarEvent], now: Date) -> CalendarEvent? {
        let upcoming = events.filter { $0.end > now }
        return upcoming.filter { !$0.isAllDay }.min { $0.start < $1.start }
            ?? upcoming.filter(\.isAllDay).min { $0.start < $1.start }
    }
}
