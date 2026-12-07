import Foundation

extension EnergyDay {
    /// Le total couvre toute la journée : courbe sans trou, ou total journalier publié par Enedis.
    var isComplete: Bool { missingSlots == 0 }
}

extension EnergySummary {
    /// Écart relatif avec le même jour de la semaine précédente, en pour cent.
    var deltaPercent: Double? {
        guard let reference, reference.totalKWh > 0 else { return nil }
        return (day.totalKWh - reference.totalKWh) / reference.totalKWh * 100
    }

    /// La comparaison n'a de sens que si les deux journées sont entières.
    var isComparable: Bool {
        guard let reference else { return false }
        return day.isComplete && reference.isComplete
    }
}

/// Mesure brute de Conso API ramenée à un intervalle : puissance moyenne entre `start` et `end`.
struct PowerSample: Hashable, Sendable {
    var start: Date
    var end: Date
    /// Absente quand Enedis publie la plage sans valeur.
    var watts: Double?
}

/// Consommation d'un jour civil telle que publiée par `consommation_quotidienne`.
struct DailyEnergyValue: Hashable, Sendable {
    /// Minuit du jour à Paris.
    var day: Date
    var kWh: Double
}

enum EnergyDayBuilder {
    static let slotSeconds: TimeInterval = 1800

    /// Ramène les mesures sur la grille des demi-heures et les range par jour civil à Paris.
    /// Un pas de 10 ou 15 min est moyenné, un pas d'une heure réparti ; une demi-heure
    /// qui n'est pas entièrement couverte est comptée manquante, jamais extrapolée.
    /// Un jour sans aucune mesure n'est pas renvoyé : il n'est pas encore publié.
    static func days(from samples: [PowerSample], time: TimeContext) -> [EnergyDay] {
        // Le décalage de Paris est toujours un nombre entier d'heures : les demi-heures locales
        // tombent sur les demi-heures absolues, d'où un index global indépendant du jour.
        var energy: [Int: Double] = [:]
        var covered: [Int: Double] = [:]
        for sample in samples {
            guard let watts = sample.watts, watts.isFinite, sample.end > sample.start else { continue }
            var cursor = sample.start
            while cursor < sample.end {
                let slot = slotIndex(of: cursor)
                let slotEnd = Date(timeIntervalSinceReferenceDate: Double(slot + 1) * slotSeconds)
                let pieceEnd = min(slotEnd, sample.end)
                let seconds = pieceEnd.timeIntervalSince(cursor)
                energy[slot, default: 0] += watts * seconds
                covered[slot, default: 0] += seconds
                cursor = pieceEnd
            }
        }

        var bySlotDay: [Date: [EnergyPoint]] = [:]
        for (slot, seconds) in covered where seconds >= slotSeconds - 1 {
            let start = Date(timeIntervalSinceReferenceDate: Double(slot) * slotSeconds)
            // Plusieurs mesures sur la même plage (doublon d'Enedis) : on garde la moyenne.
            let watts = (energy[slot] ?? 0) / seconds
            bySlotDay[time.startOfDay(start), default: []].append(EnergyPoint(start: start, watts: watts))
        }

        return bySlotDay.keys.sorted().map { dayStart in
            let points = (bySlotDay[dayStart] ?? []).sorted { $0.start < $1.start }
            return makeDay(start: dayStart, points: points, time: time)
        }
    }

    static func makeDay(start: Date, points: [EnergyPoint], time: TimeContext) -> EnergyDay {
        let interval = time.dayInterval(containing: start)
        let expected = Int((interval.duration / slotSeconds).rounded())
        let total = points.reduce(0) { $0 + $1.watts * slotSeconds / 3600 } / 1000
        let peak = points.max { $0.watts < $1.watts }
        return EnergyDay(
            date: interval.start,
            points: points,
            totalKWh: total,
            maxPowerW: peak?.watts,
            maxPowerAt: peak?.start,
            expectedSlots: expected,
            missingSlots: max(0, expected - points.count),
            hasCurve: true
        )
    }

    /// Jours connus par leur seul total (courbe de charge non activée).
    static func days(from daily: [DailyEnergyValue], time: TimeContext) -> [EnergyDay] {
        daily.map { value in
            let interval = time.dayInterval(containing: value.day)
            return EnergyDay(
                date: interval.start,
                points: [],
                totalKWh: value.kWh,
                maxPowerW: nil,
                maxPowerAt: nil,
                expectedSlots: Int((interval.duration / slotSeconds).rounded()),
                missingSlots: 0,
                hasCurve: false
            )
        }
        .sorted { $0.date < $1.date }
    }

    private static func slotIndex(of date: Date) -> Int {
        Int((date.timeIntervalSinceReferenceDate / slotSeconds).rounded(.down))
    }
}

enum EnergySummaryBuilder {
    /// Dernière journée publiée avant aujourd'hui, comparée au même jour de la semaine précédente.
    static func summary(days: [EnergyDay], now: Date, pricePerKWh: Double, time: TimeContext) -> EnergySummary? {
        let today = time.startOfDay(now)
        guard let day = days.filter({ $0.date < today }).max(by: { $0.date < $1.date }) else { return nil }
        let referenceDate = time.startOfDay(day.date, offsetDays: -7)
        let reference = days.first { $0.date == referenceDate }
        return EnergySummary(day: day, reference: reference, pricePerKWh: pricePerKWh)
    }
}
