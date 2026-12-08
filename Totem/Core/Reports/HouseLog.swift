import Foundation
import os

extension Log {
    static let reports = Logger(subsystem: "fr.piegelin.totem", category: "reports")
}

/// Ce que Totem a vu de la maison pendant un jour civil à Paris. Les durées sont en secondes.
struct HouseLogDay: Codable, Equatable, Sendable {
    /// Consommation Linky du jour, quand elle est connue (au mieux le lendemain).
    var energyKWh: Double?
    var presentSeconds: Double = 0
    var absentSeconds: Double = 0
    /// Lampes allumées (hors prise du chargeur) pendant que la maison est vide.
    var lightsAwaySeconds: Double = 0
    /// Recettes suivies au moins cinq minutes en mode cuisine, dans l'ordre.
    var recipes: [String] = []
    /// Minuteurs de cuisine arrivés au bout.
    var timers = 0
    var goodNights = 0
    var fireplaceSessions = 0
    /// Sites passés à l'état « tombé » ce jour-là.
    var siteIncidents = 0
    /// Somme sur les sites tombés : deux sites tombés dix minutes comptent vingt minutes.
    var siteDownSeconds: Double = 0

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        energyKWh = c.value(.energyKWh, default: nil)
        presentSeconds = c.value(.presentSeconds, default: 0)
        absentSeconds = c.value(.absentSeconds, default: 0)
        lightsAwaySeconds = c.value(.lightsAwaySeconds, default: 0)
        recipes = c.value(.recipes, default: [])
        timers = c.value(.timers, default: 0)
        goodNights = c.value(.goodNights, default: 0)
        fireplaceSessions = c.value(.fireplaceSessions, default: 0)
        siteIncidents = c.value(.siteIncidents, default: 0)
        siteDownSeconds = c.value(.siteDownSeconds, default: 0)
    }
}

/// Mémoire du relevé entre deux passages, pour compter les changements une seule fois.
struct HouseLogMemory: Codable, Equatable, Sendable {
    var lastSampleAt: Date?
    var wasGoodNight = false
    var wasFireplace = false
    var cookingRecipeId: UUID?
    var cookingSeconds: Double = 0
    var cookingCounted = false
    /// Derniers minuteurs comptés, bornés.
    var countedTimerIds: [UUID] = []
    var downSiteIds: [UUID] = []

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastSampleAt = c.value(.lastSampleAt, default: nil)
        wasGoodNight = c.value(.wasGoodNight, default: false)
        wasFireplace = c.value(.wasFireplace, default: false)
        cookingRecipeId = c.value(.cookingRecipeId, default: nil)
        cookingSeconds = c.value(.cookingSeconds, default: 0)
        cookingCounted = c.value(.cookingCounted, default: false)
        countedTimerIds = c.value(.countedTimerIds, default: [])
        downSiteIds = c.value(.downSiteIds, default: [])
    }
}

/// Journal de la maison (fichier `house-log`) : un résumé par jour, 13 mois au plus.
struct HouseLog: Codable, Equatable, Sendable {
    /// Clé : jour civil à Paris, « 2026-12-08 ».
    var days: [String: HouseLogDay] = [:]
    var memory = HouseLogMemory()

    init(days: [String: HouseLogDay] = [:]) {
        self.days = days
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw: [String: LossyDay] = c.value(.days, default: [:])
        days = raw.compactMapValues(\.day)
        memory = c.value(.memory, default: HouseLogMemory())
    }

    private struct LossyDay: Decodable {
        let day: HouseLogDay?

        init(from decoder: any Decoder) throws {
            day = try? HouseLogDay(from: decoder)
        }
    }
}

/// Ce que Totem voit à un instant, lu dans les services.
struct HouseObservation: Equatable, Sendable {
    struct Cooking: Equatable, Sendable {
        var recipeId: UUID
        var title: String
    }

    struct FinishedTimer: Equatable, Sendable {
        var id: UUID
        var endedAt: Date
    }

    struct EnergyDayTotal: Equatable, Sendable {
        /// Minuit du jour à Paris.
        var day: Date
        var kWh: Double
    }

    var presence: PresenceState = .unknown
    /// Lampes allumées hors chargeur ; nil quand le pont n'est pas relié.
    var lightsOn: Int?
    var isGoodNight = false
    var isFireplace = false
    var cooking: Cooking?
    var finishedTimers: [FinishedTimer] = []
    var downSiteIds: Set<UUID> = []
    var energyDays: [EnergyDayTotal] = []
}

enum HouseLogRules {
    /// Au-delà, l'app n'a pas tourné entre deux passages : l'intervalle n'est pas attribué.
    static let maxGap: TimeInterval = 10 * 60
    /// Temps passé en mode cuisine sur une recette pour la compter comme faite.
    static let cookingThreshold: TimeInterval = 5 * 60
    static let retentionMonths = 13
    static let maxTimerIds = 100
    static let maxRecipesPerDay = 8

    /// « 2026-12-08 » dans le fuseau de la maison.
    static func dayKey(_ date: Date, time: TimeContext) -> String {
        let parts = time.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Minuit à Paris du jour « 2026-12-08 ».
    static func day(fromKey key: String, time: TimeContext) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return time.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Découpe un intervalle aux minuits de Paris : (jour, secondes). Les jours de changement d'heure
    /// durent 23 ou 25 heures.
    static func split(from start: Date, to end: Date, time: TimeContext) -> [(key: String, seconds: TimeInterval)] {
        var parts: [(key: String, seconds: TimeInterval)] = []
        var cursor = start
        while cursor < end {
            let next = min(end, time.startOfDay(cursor, offsetDays: 1))
            guard next > cursor else { break }
            parts.append((dayKey(cursor, time: time), next.timeIntervalSince(cursor)))
            cursor = next
        }
        return parts
    }

    /// Ajoute une observation au journal. Renvoie vrai si un fait compté a changé (à enregistrer vite) ;
    /// les durées seules s'enregistrent par paquets.
    @discardableResult
    static func record(_ observation: HouseObservation, at now: Date, into log: inout HouseLog, time: TimeContext) -> Bool {
        var memory = log.memory
        var counted = false

        if let last = memory.lastSampleAt, now > last, now.timeIntervalSince(last) <= maxGap {
            let elapsed = now.timeIntervalSince(last)
            for (key, seconds) in split(from: last, to: now, time: time) {
                var day = log.days[key] ?? HouseLogDay()
                switch observation.presence {
                case .present: day.presentSeconds += seconds
                case .absent: day.absentSeconds += seconds
                case .unknown: break
                }
                if observation.presence == .absent, (observation.lightsOn ?? 0) > 0 {
                    day.lightsAwaySeconds += seconds
                }
                day.siteDownSeconds += seconds * Double(observation.downSiteIds.intersection(memory.downSiteIds).count)
                log.days[key] = day
            }
            if let cooking = observation.cooking, cooking.recipeId == memory.cookingRecipeId {
                memory.cookingSeconds += elapsed
            }
        }

        let today = dayKey(now, time: time)
        func update(_ key: String, _ change: (inout HouseLogDay) -> Void) {
            var day = log.days[key] ?? HouseLogDay()
            change(&day)
            log.days[key] = day
            counted = true
        }

        if observation.isGoodNight, !memory.wasGoodNight {
            update(today) { $0.goodNights += 1 }
        }
        if observation.isFireplace, !memory.wasFireplace {
            update(today) { $0.fireplaceSessions += 1 }
        }
        memory.wasGoodNight = observation.isGoodNight
        memory.wasFireplace = observation.isFireplace

        if observation.cooking?.recipeId != memory.cookingRecipeId {
            memory.cookingRecipeId = observation.cooking?.recipeId
            memory.cookingSeconds = 0
            memory.cookingCounted = false
        }
        if let cooking = observation.cooking, !memory.cookingCounted, memory.cookingSeconds >= cookingThreshold {
            memory.cookingCounted = true
            update(today) { day in
                guard day.recipes.count < maxRecipesPerDay else { return }
                day.recipes.append(cooking.title)
            }
        }

        for timer in observation.finishedTimers where !memory.countedTimerIds.contains(timer.id) {
            memory.countedTimerIds.append(timer.id)
            update(dayKey(timer.endedAt, time: time)) { $0.timers += 1 }
        }
        if memory.countedTimerIds.count > maxTimerIds {
            memory.countedTimerIds.removeFirst(memory.countedTimerIds.count - maxTimerIds)
        }

        let newlyDown = observation.downSiteIds.subtracting(memory.downSiteIds)
        if !newlyDown.isEmpty {
            update(today) { $0.siteIncidents += newlyDown.count }
        }
        memory.downSiteIds = observation.downSiteIds.sorted { $0.uuidString < $1.uuidString }

        for energy in observation.energyDays where energy.kWh.isFinite && energy.kWh >= 0 {
            let key = dayKey(energy.day, time: time)
            guard log.days[key]?.energyKWh != energy.kWh else { continue }
            update(key) { $0.energyKWh = energy.kWh }
        }

        memory.lastSampleAt = now
        log.memory = memory
        if prune(&log, now: now, time: time) { counted = true }
        return counted
    }

    /// Retire les jours de plus de 13 mois. Renvoie vrai si un jour est parti.
    @discardableResult
    static func prune(_ log: inout HouseLog, now: Date, time: TimeContext) -> Bool {
        let limit = time.calendar.date(byAdding: .month, value: -retentionMonths, to: time.startOfDay(now)) ?? now
        let oldest = dayKey(limit, time: time)
        let before = log.days.count
        log.days = log.days.filter { $0.key >= oldest }
        return log.days.count != before
    }

    /// Totaux d'énergie à noter. Un jour dont la courbe a des demi-heures manquantes fausserait les totaux :
    /// il attend d'être complet. Sans courbe, le total journalier d'Enedis vaut pour la journée entière.
    static func energyDays(from summary: EnergySummary?) -> [HouseObservation.EnergyDayTotal] {
        guard let summary else { return [] }
        return [summary.reference, summary.day].compactMap { day in
            guard let day, !day.hasCurve || day.missingSlots == 0 else { return nil }
            return HouseObservation.EnergyDayTotal(day: day.date, kWh: day.totalKWh)
        }
    }
}
