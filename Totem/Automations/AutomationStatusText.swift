import Foundation

/// Textes d'état des Réglages, en règles pures.
enum AutomationStatusText {
    /// « Chambre : lumière allumée demain à 8:40 », « Chambre : lumière éteinte aujourd'hui à 9:10 ».
    static func nextMorningAction(now: Date, settings: AutomationSettings, outlook: DayOutlook?, state: MorningLightState,
                                  roomName: (Room.ID) -> String?, format: FrenchFormat) -> String {
        let time = format.time
        if let off = MorningLightRule.pendingOff(now: now, settings: settings, state: state, time: time) {
            let litRoom = state.litRoomId.flatMap(roomName) ?? "Pièce"
            return "\(litRoom) : lumière éteinte \(when(off, now: now, format: format))"
        }
        let room = settings.morningRoomId.flatMap(roomName) ?? "Pièce"
        guard settings.morningLightEnabled else { return "Lumière du matin désactivée" }
        guard settings.morningRoomId != nil else { return "Choisir la pièce de la lumière du matin" }
        guard MorningLightRule.window(on: now, settings: settings, time: time) != nil else {
            return "L'heure de fin doit suivre l'heure de début"
        }
        guard let outlook else { return "Calcul des jours au bureau en cours" }
        if outlook.verdict(for: now, time: time) == .calendarUnavailable {
            return "Agenda non relié : pas de lumière du matin"
        }
        guard let next = MorningLightRule.nextOn(now: now, settings: settings, outlook: outlook, state: state, time: time) else {
            return "Pas de jour au bureau dans les \(DayOutlook.horizonDays) prochains jours"
        }
        if next <= now { return "\(room) : lumière allumée dès que possible" }
        return "\(room) : lumière allumée \(when(next, now: now, format: format))"
    }

    /// « aujourd'hui à 8:40 », « demain à 8:40 », « lundi 14 à 8:40 ».
    static func when(_ date: Date, now: Date, format: FrenchFormat) -> String {
        let day = format.relativeDay(date, now: now)
        return "\(day.prefix(1).lowercased() + day.dropFirst()) à \(format.clock(date))"
    }

    static func battery(level: Double?, state: BatteryState) -> String {
        guard let percent = ChargeRule.percent(level) else { return "Batterie illisible" }
        return "\(percent)\u{00A0}%, \(state.label.lowercased())"
    }

    static func plug(_ status: PlugStatus, name: String?) -> String {
        switch status {
        case .notConfigured: "Aucune prise choisie"
        case .unavailable(let reason): reason
        case .ready(let isOn): "\(name ?? "Prise") : \(isOn ? "sous tension" : "hors tension")"
        }
    }

    static func sun(_ sun: SunTimes?, format: FrenchFormat) -> String {
        guard let sun else { return "Inconnus" }
        let source = switch sun.source {
        case .weather: "météo"
        case .computed: "calcul local"
        case .fixed: "heures par défaut"
        }
        return "\(format.clock(sun.sunrise)) et \(format.clock(sun.sunset)) (\(source))"
    }
}
