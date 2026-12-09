import Foundation

/// Résumé du lendemain affiché par Bonne nuit avant l'écran sombre.
struct NightSummary: Equatable, Sendable {
    /// Minuit du jour résumé.
    var day: Date
    var events: [CalendarEvent]
    var forecast: DayForecast?
    /// Bacs ramassés ce jour-là, à sortir ce soir.
    var bins: [BinRule]
}

enum GoodNightRules {
    /// Avant cette heure, « demain » est déjà aujourd'hui : à 1 h, on résume la journée qui commence.
    static let lateNightEndHour = 5
    static let maxEvents = 4

    /// Agenda du lendemain sur l'écran Bonne nuit : nil en mode Invité, où il n'est pas montré du tout
    /// (Bonne nuit passe devant l'écran Invité et peut se lancer depuis l'iPhone pendant que des invités sont là).
    static func visibleEvents(_ events: [CalendarEvent], isGuest: Bool) -> [CalendarEvent]? {
        isGuest ? nil : events
    }
    /// Luminosité du chevet tamisé, en %.
    static let bedsideBrightness = 10
    /// Blanc très chaud pour le chevet (environ 2 200 K).
    static let bedsideMirek = 454
    static let fadeMilliseconds = 15_000

    /// Libellé de l'étape musique : le titre arrêté, comme le nom du chevet pour l'étape 2 (« En pause » répétait
    /// l'intitulé de l'étape). nil si la lecture continue malgré la pause.
    static func musicStepLabel(wasPlaying: Bool, title: String?, stillPlaying: Bool) -> String? {
        guard wasPlaying else { return "Rien en lecture" }
        guard !stillPlaying else { return nil }
        return title?.nonEmptyTrimmed ?? "Lecture arrêtée"
    }

    static func summaryDay(now: Date, time: TimeContext) -> Date {
        let hour = time.wallClock(of: now).hour
        return time.startOfDay(now, offsetDays: hour < lateNightEndHour ? 0 : 1)
    }

    static func summary(now: Date, time: TimeContext, events: [CalendarEvent], daily: [DayForecast], bins: BinSettings) -> NightSummary {
        let day = summaryDay(now: now, time: time)
        let interval = DateInterval(start: day, end: time.startOfDay(day, offsetDays: 1))
        let dayEvents = events
            .filter { $0.start < interval.end && $0.end > interval.start }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
                return lhs.start < rhs.start
            }
        let weekday = time.weekday(of: day)
        let isDone = bins.doneCollectionDays.contains { time.isSameDay($0, day) }
        return NightSummary(
            day: day,
            events: Array(dayEvents.prefix(maxEvents)),
            forecast: daily.first { time.isSameDay($0.date, day) },
            bins: isDone ? [] : bins.rules.filter { $0.weekday == weekday }
        )
    }

    /// Lampes à éteindre en fondu : toutes celles allumées et joignables, sauf le chevet et la
    /// prise du chargeur de l'iPad.
    static func lightsToFade(_ lights: [Light], bedsideId: Light.ID?, chargerId: Light.ID?) -> [Light.ID] {
        lights
            .filter { $0.isOn && $0.isReachable && $0.id != bedsideId && $0.id != chargerId }
            .map(\.id)
    }

    static func bedsidePatch(for light: Light) -> LightPatch {
        LightPatch(
            on: true,
            brightness: light.supportsDimming ? bedsideBrightness : nil,
            mirek: light.supportsTemperature ? bedsideMirek : nil,
            transitionMs: fadeMilliseconds
        )
    }

    /// Prochaine occurrence de l'heure de réveil, strictement après `now`.
    static func nextWake(after now: Date, at wake: WallClock, time: TimeContext) -> Date {
        let today = time.date(on: now, at: wake)
        return today > now ? today : time.date(on: time.startOfDay(now, offsetDays: 1), at: wake)
    }
}
