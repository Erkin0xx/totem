import Foundation

/// Ce que la lumière du matin a déjà fait, par jour. Persisté : un redémarrage au milieu de la fenêtre
/// ne rallume pas la pièce, et l'extinction ne vise que la pièce que Totem a allumée.
struct MorningLightState: Codable, Hashable, Sendable {
    /// Jour dont l'allumage a été décidé (allumé ou écarté).
    var onHandledDay: Date?
    /// Jour et pièce allumés par Totem.
    var litDay: Date?
    var litRoomId: String?
    var offHandledDay: Date?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onHandledDay = c.value(.onHandledDay, default: nil)
        litDay = c.value(.litDay, default: nil)
        litRoomId = c.value(.litRoomId, default: nil)
        offHandledDay = c.value(.offHandledDay, default: nil)
    }
}

enum MorningLightAction: Hashable, Sendable {
    case turnOn(roomId: String)
    case turnOff(roomId: String)
    case skipped(DayVerdict)
    case skippedAbsent
    /// L'extinction n'a pas pu se faire à l'heure (app en veille) et il est trop tard pour la rattraper.
    case offMissed(roomId: String)
}

/// Lumière du matin : la pièce s'allume à l'heure de début les jours au bureau et s'éteint à l'heure de fin.
///
/// Rattrapage : une minute ratée (veille, redémarrage) n'est rejouée que si l'action a encore un sens.
/// L'allumage n'a lieu qu'entre le début et la fin ; à 9:30, la pièce « de 8:40 » reste éteinte.
/// L'extinction se rattrape pendant `offCatchUp`, au-delà la lampe a pu être rallumée à la main.
enum MorningLightRule {
    static let offCatchUp: TimeInterval = 60 * 60

    struct Window: Hashable, Sendable {
        var on: Date
        var off: Date
    }

    /// Fenêtre du jour qui contient `date`, nil si la fin n'est pas après le début.
    static func window(on date: Date, settings: AutomationSettings, time: TimeContext) -> Window? {
        let day = time.startOfDay(date)
        let on = time.date(on: day, at: settings.morningOn)
        let off = time.date(on: day, at: settings.morningOff)
        guard off > on else { return nil }
        return Window(on: on, off: off)
    }

    static func evaluate(now: Date, settings: AutomationSettings, verdict: DayVerdict?, presence: PresenceState,
                         state: inout MorningLightState, time: TimeContext) -> MorningLightAction? {
        let day = time.startOfDay(now)
        guard let window = window(on: now, settings: settings, time: time) else { return nil }

        if state.litDay == day, state.offHandledDay != day, now >= window.off, let roomId = state.litRoomId {
            state.offHandledDay = day
            return now < window.off.addingTimeInterval(offCatchUp) ? .turnOff(roomId: roomId) : .offMissed(roomId: roomId)
        }

        guard state.onHandledDay != day, now >= window.on, now < window.off,
              settings.morningLightEnabled, let roomId = settings.morningRoomId else { return nil }
        // Verdict pas encore calculé : on attend, la fenêtre reste ouverte jusqu'à l'heure de fin.
        guard let verdict else { return nil }
        state.onHandledDay = day
        guard verdict.isOffice else { return .skipped(verdict) }
        guard presence != .absent else { return .skippedAbsent }
        state.litDay = day
        state.litRoomId = roomId
        return .turnOn(roomId: roomId)
    }

    /// Prochain allumage prévu, d'après les verdicts connus. Nil si aucun jour au bureau connu à l'horizon.
    static func nextOn(now: Date, settings: AutomationSettings, outlook: DayOutlook?, state: MorningLightState,
                       time: TimeContext) -> Date? {
        guard settings.morningLightEnabled, settings.morningRoomId != nil, let outlook else { return nil }
        for offset in 0..<DayOutlook.horizonDays {
            let day = time.startOfDay(now, offsetDays: offset)
            guard let window = window(on: day, settings: settings, time: time) else { return nil }
            if offset == 0, state.onHandledDay == day || now >= window.off { continue }
            if outlook.verdict(for: day, time: time) == .office { return window.on }
        }
        return nil
    }

    /// Extinction encore à venir aujourd'hui, si Totem a allumé la pièce.
    static func pendingOff(now: Date, settings: AutomationSettings, state: MorningLightState, time: TimeContext) -> Date? {
        let day = time.startOfDay(now)
        guard state.litDay == day, state.offHandledDay != day,
              let window = window(on: now, settings: settings, time: time) else { return nil }
        return window.off
    }
}
