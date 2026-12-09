import Foundation

// Règles de la page Météo (décision 030). Pures, sans réseau ; l'heure est toujours passée en paramètre.

// MARK: Bande des heures

/// Colonne de la bande des heures : une heure de prévision, ou le lever ou le coucher du soleil glissé à sa place,
/// comme dans l'app Météo.
enum HourStripItem: Hashable, Identifiable, Sendable {
    case hour(HourForecast)
    case sunrise(Date)
    case sunset(Date)

    struct ID: Hashable, Sendable {
        var time: Date
        /// 0 : heure, 1 : lever, 2 : coucher. Un lever pile à l'heure ne prend pas l'identité de l'heure.
        var kind: Int
    }

    var time: Date {
        switch self {
        case .hour(let hour): hour.time
        case .sunrise(let date), .sunset(let date): date
        }
    }

    var id: ID {
        switch self {
        case .hour(let hour): ID(time: hour.time, kind: 0)
        case .sunrise(let date): ID(time: date, kind: 1)
        case .sunset(let date): ID(time: date, kind: 2)
        }
    }
}

enum HourStripRules {
    /// Colonnes visibles à la fois : environ 70 pt chacune dans la carte.
    static let visibleCount = 8
    /// Sans mouvement de la bande depuis ce délai, elle revient sur l'heure en cours : la vue de repos d'un écran
    /// mural commence maintenant.
    static let returnDelay: TimeInterval = 60

    /// Les heures reçues, dans l'ordre, et les levers et couchers qui tombent entre maintenant et la fin de la
    /// dernière heure. Un lever à 8:14 se place après la colonne de 8 h.
    static func items(hours: [HourForecast], days: [DayForecast], now: Date) -> [HourStripItem] {
        let sorted = hours.sorted { $0.time < $1.time }
        guard let first = sorted.first, let last = sorted.last else { return [] }
        let end = last.time.addingTimeInterval(3600)
        let start = max(now, first.time)
        var items = sorted.map(HourStripItem.hour)
        for day in days {
            if let sunrise = day.sunrise, sunrise > start, sunrise < end { items.append(.sunrise(sunrise)) }
            if let sunset = day.sunset, sunset > start, sunset < end { items.append(.sunset(sunset)) }
        }
        return items.enumerated().sorted { lhs, rhs in
            lhs.element.time == rhs.element.time ? lhs.offset < rhs.offset : lhs.element.time < rhs.element.time
        }.map(\.element)
    }

    static func returnsToNow(lastMove: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastMove) >= returnDelay
    }

    /// Première colonne visible après « Heures suivantes » (`pages` positif) ou « Heures précédentes » (négatif),
    /// bornée pour que la bande reste pleine.
    static func leadingIndex(from index: Int, pages: Int, count: Int) -> Int {
        let last = max(0, count - visibleCount)
        return min(last, max(0, index + pages * visibleCount))
    }
}

// MARK: Pluie

/// Carte de la pluie : dans l'heure d'abord (quarts d'heure), sinon la prochaine heure où elle devient probable,
/// sinon rien dans les heures de la bande. Toujours présente, pour que la page garde sa forme.
enum RainGlance: Hashable, Sendable {
    case soon(RainOutlook)
    case later(start: Date, probability: Int)
    case dry

    /// À partir de cette probabilité, une heure est dite pluvieuse : en dessous, c'est le « peut-être » de la
    /// bande des heures, pas une annonce.
    static let likelyThreshold = 50

    static func evaluate(nowcast: RainNowcast?, hours: [HourForecast], now: Date) -> RainGlance {
        if let outlook = RainOutlook.evaluate(nowcast, now: now) { return .soon(outlook) }
        let wet = hours.sorted { $0.time < $1.time }.first {
            $0.time > now && ($0.precipitationProbability ?? 0) >= likelyThreshold
        }
        guard let wet else { return .dry }
        return .later(start: wet.time, probability: min(100, wet.precipitationProbability ?? likelyThreshold))
    }

    /// « Pluie à 9 h 05 », « Pluie probable vers 18 h, 60 % », « Pas de pluie prévue d'ici 24 heures ».
    func spoken(format: FrenchFormat, hours: Int) -> String {
        switch self {
        case .soon(let outlook): outlook.text(format: format)
        case .later(let start, let probability):
            "Pluie probable vers \(format.spokenClock(start)), \(format.percent(Double(probability)))"
        case .dry: "Pas de pluie prévue d'ici \(hours) heures"
        }
    }
}

// MARK: Plages de température

/// Barres de plage de la liste des jours : chaque jour place son minimum et son maximum sur l'échelle commune
/// à tous les jours affichés, comme l'app Météo.
enum TemperatureRangeRules {
    /// Largeur minimale d'une barre, en fraction : un jour à amplitude nulle reste visible.
    static let minimumSpan = 0.04

    /// Plus bas minimum et plus haut maximum des jours, température actuelle comprise.
    static func bounds(_ days: [DayForecast], current: Double? = nil) -> ClosedRange<Double>? {
        var values = days.flatMap { [$0.minC, $0.maxC] }
        if let current { values.append(current) }
        values = values.filter(\.isFinite)
        guard let low = values.min(), let high = values.max() else { return nil }
        return low...high
    }

    /// Fraction d'une valeur sur l'échelle, de 0 à 1 ; 0,5 si l'échelle est plate.
    static func position(_ value: Double, in bounds: ClosedRange<Double>) -> Double {
        let width = bounds.upperBound - bounds.lowerBound
        guard width > 0 else { return 0.5 }
        return min(1, max(0, (value - bounds.lowerBound) / width))
    }

    /// Début et fin de la barre d'un jour, en fractions.
    static func span(min: Double, max: Double, in bounds: ClosedRange<Double>) -> (start: Double, end: Double) {
        var start = position(Swift.min(min, max), in: bounds)
        var end = position(Swift.max(min, max), in: bounds)
        if end - start < minimumSpan {
            let middle = (start + end) / 2
            start = Swift.max(0, Swift.min(1 - minimumSpan, middle - minimumSpan / 2))
            end = start + minimumSpan
        }
        return (start, end)
    }
}

// MARK: Vent

/// Huit directions, d'où vient le vent.
enum CompassPoint: Int, CaseIterable, Sendable {
    case north, northEast, east, southEast, south, southWest, west, northWest

    /// « NO », comme sur une boussole française.
    var short: String {
        switch self {
        case .north: "N"
        case .northEast: "NE"
        case .east: "E"
        case .southEast: "SE"
        case .south: "S"
        case .southWest: "SO"
        case .west: "O"
        case .northWest: "NO"
        }
    }

    /// « Vent d'ouest », « Vent du nord-est ».
    var origin: String {
        switch self {
        case .north: "du nord"
        case .northEast: "du nord-est"
        case .east: "d'est"
        case .southEast: "du sud-est"
        case .south: "du sud"
        case .southWest: "du sud-ouest"
        case .west: "d'ouest"
        case .northWest: "du nord-ouest"
        }
    }

    /// Direction météorologique en degrés (0 : nord, 90 : est), quelconque, même négative ou au-delà de 360.
    static func from(degrees: Double) -> CompassPoint? {
        guard degrees.isFinite else { return nil }
        let normalized = degrees.truncatingRemainder(dividingBy: 360) + (degrees < 0 ? 360 : 0)
        return CompassPoint(rawValue: Int((normalized / 45).rounded()) % 8)
    }
}

enum WindRules {
    /// Les rafales ne sont montrées que si elles dépassent le vent moyen d'au moins ce nombre de km/h.
    static let gustMargin = 5.0

    static func shownGusts(speed: Double, gusts: Double?) -> Double? {
        guard let gusts, gusts.isFinite, gusts >= speed + gustMargin else { return nil }
        return gusts
    }

    /// « Vent d'ouest, 12 km/h, rafales à 31 km/h ».
    static func spoken(speed: Double, direction: Double?, gusts: Double?) -> String {
        var text = "Vent"
        if speed >= 1, let point = direction.flatMap(CompassPoint.from(degrees:)) { text += " \(point.origin)" }
        text += ", \(Int(jsRound(speed))) km/h"
        if let gusts = shownGusts(speed: speed, gusts: gusts) { text += ", rafales à \(Int(jsRound(gusts))) km/h" }
        return text
    }
}

// MARK: UV

/// Échelle de l'OMS.
enum UVLevel: Int, CaseIterable, Comparable, Sendable {
    case low, moderate, high, veryHigh, extreme

    var label: String {
        switch self {
        case .low: "Faible"
        case .moderate: "Modéré"
        case .high: "Élevé"
        case .veryHigh: "Très élevé"
        case .extreme: "Extrême"
        }
    }

    /// L'indice arrondi à l'entier, comme il est affiché : 2,6 se lit « 3, modéré ».
    static func level(_ index: Double) -> UVLevel {
        switch jsRound(max(0, index)) {
        case ..<3: .low
        case ..<6: .moderate
        case ..<8: .high
        case ..<11: .veryHigh
        default: .extreme
        }
    }

    static func < (lhs: UVLevel, rhs: UVLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Ligne sous l'indice UV : ce qu'il faut faire, ou à quoi s'attendre.
enum UVNote: Hashable, Sendable {
    /// Se protéger : de `start` (maintenant si `start` est passé) jusqu'à `end`.
    case protection(start: Date, end: Date)
    case maxToday(Int)
    case maxTomorrow(Int)
}

enum UVRules {
    /// À partir de 3, l'OMS conseille de se protéger.
    static let protectionThreshold = 3.0
    /// Plus haut repère de la jauge : 11 et au-delà, extrême.
    static let scaleTop = 11.0

    /// Indice affiché : l'actuel, sinon celui de l'heure en cours.
    static func current(_ current: CurrentWeather, hours: [HourForecast], now: Date) -> Double? {
        if let index = current.uvIndex { return index }
        return hours.first { $0.time <= now && now < $0.time.addingTimeInterval(3600) }?.uvIndex
    }

    /// Fenêtre de protection qui reste aujourd'hui ; sinon le maximum du jour tant que le soleil n'est pas couché,
    /// puis celui de demain.
    static func note(hours: [HourForecast], days: [DayForecast], now: Date, time: TimeContext) -> UVNote? {
        let today = time.startOfDay(now)
        let tomorrow = time.startOfDay(now, offsetDays: 1)
        let strong = hours.filter {
            $0.time.addingTimeInterval(3600) > now && $0.time < tomorrow && ($0.uvIndex ?? 0) >= protectionThreshold
        }.sorted { $0.time < $1.time }
        if let first = strong.first, let last = strong.last {
            return .protection(start: first.time, end: last.time.addingTimeInterval(3600))
        }
        let todayForecast = days.first { $0.date == today }
        let isEvening = todayForecast?.sunset.map { now >= $0 } ?? false
        if !isEvening, let max = todayForecast?.uvIndexMax { return .maxToday(Int(jsRound(max))) }
        if let max = days.first(where: { $0.date == tomorrow })?.uvIndexMax { return .maxTomorrow(Int(jsRound(max))) }
        return nil
    }

    /// « Protection jusqu'à 16 h », « Protection de 11 h à 16 h », « Maximum 2 aujourd'hui », « Maximum 4 demain ».
    static func text(_ note: UVNote, now: Date, format: FrenchFormat) -> String {
        switch note {
        case .protection(let start, let end):
            start <= now ? "Protection jusqu'à \(format.spokenClock(end))"
                : "Protection de \(format.spokenClock(start)) à \(format.spokenClock(end))"
        case .maxToday(let value): "Maximum \(value) aujourd'hui"
        case .maxTomorrow(let value): "Maximum \(value) demain"
        }
    }

    /// « Indice UV 3, modéré, protection jusqu'à 16 h ».
    static func spoken(index: Double, note: UVNote?, now: Date, format: FrenchFormat) -> String {
        let value = Int(jsRound(max(0, index)))
        var text = "Indice UV \(value), \(UVLevel.level(index).label.lowercased())"
        if let note { text += ", " + self.text(note, now: now, format: format).lowercased() }
        return text
    }
}
