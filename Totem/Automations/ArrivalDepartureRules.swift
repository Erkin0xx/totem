import Foundation

/// Réactions à l'arrivée et au départ (CDC 5.6), en règles pures.
enum ArrivalDepartureRules {
    /// Au-delà, un événement reçu en retard (veille, reconnexion) ne déclenche plus ce qui n'a de sens
    /// qu'au moment même : lampes de l'arrivée, pense-bête du départ.
    static let freshness: TimeInterval = 15 * 60

    static func isFresh(_ event: PresenceEvent, now: Date) -> Bool {
        now.timeIntervalSince(event.createdAt) <= freshness
    }

    // MARK: Arrivée

    /// Pièces de l'arrivée : celles des Réglages, sinon celles qui s'appellent Salon ou Entrée.
    static func arrivalRooms(settings: AutomationSettings, rooms: [Room]) -> [Room] {
        if !settings.arrivalRoomIds.isEmpty {
            return rooms.filter { settings.arrivalRoomIds.contains($0.id) }
        }
        let names: Set<String> = ["salon", "entree"]
        return rooms.filter { names.contains($0.name.matchKey) }
    }

    struct ArrivalLights: Hashable, Sendable {
        /// Lampes remises comme au départ (allumées à ce moment-là, dans les pièces de l'arrivée).
        var restore: LightSnapshot?
        /// Pièces sans ambiance gardée : allumées telles quelles.
        var roomIdsToTurnOn: [Room.ID]

        var isEmpty: Bool { restore == nil && roomIdsToTurnOn.isEmpty }
    }

    static func arrivalLights(rooms: [Room], lights: [Light], ambiance: LightSnapshot?, restoreAmbiance: Bool,
                              chargerId: Light.ID?) -> ArrivalLights {
        var states: [LightState] = []
        var toTurnOn: [Room.ID] = []
        for room in rooms {
            let memberIds = Set(lights.filter { $0.roomId == room.id && $0.id != chargerId }.map(\.id))
            let kept = restoreAmbiance
                ? (ambiance?.states ?? []).filter { memberIds.contains($0.lightId) && $0.isOn }
                : []
            if kept.isEmpty {
                toTurnOn.append(room.id)
            } else {
                states += kept
            }
        }
        let restore = states.isEmpty ? nil : LightSnapshot(takenAt: ambiance?.takenAt ?? .distantPast, states: states)
        return ArrivalLights(restore: restore, roomIdsToTurnOn: toTurnOn)
    }

    struct ArrivalSummary: Hashable, Sendable {
        var at: Date
        var lines: [String]
    }

    static func arrivalSummary(now: Date, leftAt: Date?, messages: [Message], events: [CalendarEvent],
                               format: FrenchFormat) -> ArrivalSummary {
        var lines: [String] = []
        let fresh = messages.filter { message in leftAt.map { message.createdAt > $0 } ?? true }
        if let first = fresh.first {
            let count = fresh.count
            let label = count == 1 ? "1 message" : "\(count) messages"
            lines.append("\(label) depuis ton départ : « \(clip(first.text, 80)) »")
        }
        let upcoming = events.filter { !$0.isAllDay && $0.start > now && format.time.isSameDay($0.start, now) }
        if let next = upcoming.first {
            lines.append("À suivre : \(next.title) à \(format.clock(next.start))")
        }
        if lines.isEmpty { lines.append("Rien de neuf depuis ton départ.") }
        return ArrivalSummary(at: now, lines: lines)
    }

    // MARK: Départ

    /// Ambiance gardée au départ : les lampes allumées et joignables, prise du chargeur exclue.
    /// Une lampe injoignable a un état périmé : la restaurer rallumerait n'importe quoi.
    static func ambiance(of lights: [Light], chargerId: Light.ID?, at date: Date) -> LightSnapshot? {
        let states = lights.filter { $0.isOn && $0.isReachable && $0.id != chargerId }.map {
            LightState(lightId: $0.id, isOn: true, brightness: $0.brightness, colorHex: $0.colorHex, mirek: $0.mirek,
                       activeEffect: $0.activeEffect)
        }
        return states.isEmpty ? nil : LightSnapshot(takenAt: date, states: states)
    }

    /// Lampes encore allumées, prise du chargeur exclue. Une lampe injoignable (souvent coupée à
    /// l'interrupteur) garde son dernier état connu : elle n'est pas signalée.
    static func forgottenLights(_ lights: [Light], chargerId: Light.ID?) -> [Light] {
        lights.filter { $0.isOn && $0.isReachable && $0.id != chargerId }
    }

    static func isMorningDeparture(at date: Date, settings: AutomationSettings, time: TimeContext) -> Bool {
        let start = time.date(on: date, at: settings.morningReminderStart)
        let end = time.date(on: date, at: settings.morningReminderEnd)
        return date >= start && date < end
    }

    /// Ce qu'il ne faut pas oublier en partant : parapluie si de la pluie est prévue d'ici la fin de journée,
    /// puis les messages visibles ce jour-là.
    static func reminderItems(now: Date, settings: AutomationSettings, weather: WeatherSnapshot?, nowcast: RainNowcast?,
                              messages: [Message], time: TimeContext) -> [String] {
        var items: [String] = []
        if let start = rainNote(now: now, threshold: settings.rainThresholdPercent, weather: weather, nowcast: nowcast,
                                time: time) {
            items.append(start > now ? "Parapluie : pluie à \(FrenchFormat(time: time).clock(start))"
                                     : "Parapluie : pluie dès maintenant")
        }
        items += messages.prefix(5).map { clip($0.text, 120) }
        return items
    }

    /// Heure à partir de laquelle il faut un parapluie aujourd'hui, ou nil. `now` : il pleut déjà, l'heure en
    /// cours dépasse le seuil, ou seule la probabilité du jour est connue.
    ///
    /// D'abord la pluie dans l'heure (`RainOutlook`) ; sinon la première heure jusqu'à 21 h dont la probabilité
    /// atteint le seuil, arrondie aux 5 minutes inférieures comme la pluie dans l'heure ; sans prévision horaire,
    /// la probabilité du jour, alors ramenée à `now`.
    static func rainNote(now: Date, threshold: Int, weather: WeatherSnapshot?, nowcast: RainNowcast?,
                         time: TimeContext) -> Date? {
        if let outlook = RainOutlook.evaluate(nowcast, now: now) {
            return outlook.start(now: now)
        }
        guard let weather else { return nil }
        let evening = time.date(on: now, at: WallClock(hour: 21, minute: 0))
        guard now < evening else { return nil }
        let hours = weather.hourly
            .filter { $0.time.addingTimeInterval(3600) > now && $0.time < evening }
            .sorted { $0.time < $1.time }
        if let wet = hours.first(where: { ($0.precipitationProbability ?? 0) >= threshold }) {
            let start = RainOutlook.roundedDown(wet.time)
            return start > now ? start : now
        }
        // La probabilité du jour ne sert que sans prévision horaire : une prévision horaire sèche d'ici 21 h l'emporte.
        guard weather.hourly.isEmpty || (!hours.isEmpty && hours.allSatisfy({ $0.precipitationProbability == nil })),
              let daily = weather.daily.first(where: { time.isSameDay($0.date, now) })?.precipitationProbabilityMax,
              daily >= threshold else { return nil }
        return now
    }

    private static func clip(_ text: String, _ limit: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard flat.count > limit else { return flat }
        return String(flat.prefix(limit - 1)) + "…"
    }
}
