import Foundation

/// Nébulosités d'Open-Meteo à une heure donnée, en pourcentage du ciel couvert.
struct CloudLayers: Hashable, Sendable, Codable {
    /// Nuages bas, jusqu'à environ 3 km.
    var low: Double
    /// Nuages moyens, de 3 à 8 km.
    var mid: Double
    /// Nuages hauts, au-dessus de 8 km.
    var high: Double
    /// Visibilité en mètres, nil si absente.
    var visibilityMeters: Double?
}

enum SunsetQuality: String, Hashable, Sendable, Codable, Comparable {
    case dull, fair, nice, fiery

    var label: String {
        switch self {
        case .dull: "Terne"
        case .fair: "Correct"
        case .nice: "Beau"
        case .fiery: "Flamboyant"
        }
    }

    var headline: String {
        switch self {
        case .dull: "Coucher de soleil terne"
        case .fair: "Coucher de soleil correct"
        case .nice: "Beau coucher de soleil"
        case .fiery: "Coucher de soleil flamboyant"
        }
    }

    private var order: Int {
        switch self {
        case .dull: 0
        case .fair: 1
        case .nice: 2
        case .fiery: 3
        }
    }

    static func < (lhs: SunsetQuality, rhs: SunsetQuality) -> Bool { lhs.order < rhs.order }
}

/// Estimation du ciel au coucher du soleil d'un jour.
struct SunsetSky: Hashable, Sendable, Codable {
    var sunset: Date
    /// 0 à 100.
    var score: Int
    var clouds: CloudLayers

    var quality: SunsetQuality { SunsetSkyRules.quality(score) }
    /// Phrase courte pour la carte et la notification.
    var detail: String { SunsetSkyRules.detail(clouds) }
}

/// Qualité probable du coucher de soleil d'après les nébulosités autour de son heure.
///
/// Heuristique des photographes : les nuages bas bouchent l'horizon et éteignent tout ; un voile
/// de nuages hauts ou moyens épars (20 à 60 %) attrape les couleurs et fait les plus beaux ciels ;
/// un ciel dégagé donne un beau coucher sans embrasement ; une couche haute épaisse ou une brume
/// ternissent. Ce n'est qu'une estimation : Open-Meteo donne la nébulosité au-dessus de la maison,
/// pas sur l'horizon ouest.
enum SunsetSkyRules {
    static let fieryThreshold = 75
    static let niceThreshold = 55
    static let fairThreshold = 35
    /// Après le coucher, on montre encore celui du jour pendant ce délai, puis celui du lendemain.
    static let afterglow: TimeInterval = 30 * 60

    static func quality(_ score: Int) -> SunsetQuality {
        switch score {
        case fieryThreshold...: .fiery
        case niceThreshold..<fieryThreshold: .nice
        case fairThreshold..<niceThreshold: .fair
        default: .dull
        }
    }

    static func score(_ clouds: CloudLayers) -> Int {
        let low = clamp(clouds.low) / 100
        let mid = clamp(clouds.mid)
        let high = clamp(clouds.high)
        let horizon = 1 - 0.9 * pow(low, 1.4)
        let canvas = max(high, 0.7 * mid)
        let color: Double = switch canvas {
        case ..<10: 0.7
        case ..<60: 0.7 + 0.3 * (canvas - 10) / 50
        case ..<85: 1 - 0.3 * (canvas - 60) / 25
        default: 0.7 - 0.4 * (canvas - 85) / 15
        }
        // Couche moyenne épaisse : elle masque le soleil même sans nuages bas.
        let midBlock = mid > 70 ? 1 - 0.4 * (mid - 70) / 30 : 1
        let haze: Double = switch clouds.visibilityMeters {
        case .some(let meters) where meters < 2_000: 0.3
        case .some(let meters) where meters < 5_000: 0.6
        case .some(let meters) where meters < 10_000: 0.85
        default: 1
        }
        let value = 100 * horizon * color * midBlock * haze
        return Int(min(100, max(0, value.rounded())))
    }

    static func detail(_ clouds: CloudLayers) -> String {
        let low = clouds.low, mid = clouds.mid, high = clouds.high
        if let visibility = clouds.visibilityMeters, visibility < 5_000 { return "Brume, horizon voilé" }
        if low >= 70 { return "Nuages bas, horizon bouché" }
        if mid >= 80 || high >= 85 { return "Couche nuageuse épaisse" }
        if low < 25, max(mid, high) < 10 { return "Ciel dégagé" }
        if low < 40, max(high, 0.7 * mid) >= 15 { return "Nuages hauts pour accrocher les couleurs" }
        return "Ciel en partie couvert"
    }

    /// Coucher du jour, ou du lendemain une fois celui du jour passé depuis `afterglow`.
    static func outlook(hours: [HourForecast], days: [DayForecast], now: Date, time: TimeContext) -> SunsetSky? {
        let sunsets = days.compactMap(\.sunset).filter { $0.addingTimeInterval(afterglow) > now }.sorted()
        guard let sunset = sunsets.first, let clouds = clouds(at: sunset, in: hours) else { return nil }
        return SunsetSky(sunset: sunset, score: score(clouds), clouds: clouds)
    }

    /// Nébulosité retenue : deux tiers à l'heure du coucher, un tiers une heure avant (le ciel où le soleil descend).
    static func clouds(at sunset: Date, in hours: [HourForecast]) -> CloudLayers? {
        guard let atSunset = interpolated(at: sunset, in: hours) else { return nil }
        guard let before = interpolated(at: sunset.addingTimeInterval(-3600), in: hours) else { return atSunset }
        func mix(_ a: Double, _ b: Double) -> Double { (2 * a + b) / 3 }
        let visibility: Double? = switch (atSunset.visibilityMeters, before.visibilityMeters) {
        case let (.some(a), .some(b)): mix(a, b)
        case let (a, b): a ?? b
        }
        return CloudLayers(low: mix(atSunset.low, before.low), mid: mix(atSunset.mid, before.mid),
                           high: mix(atSunset.high, before.high), visibilityMeters: visibility)
    }

    /// Valeurs d'Open-Meteo instantanées à l'heure pile : interpolation linéaire entre les deux heures encadrantes.
    static func interpolated(at date: Date, in hours: [HourForecast]) -> CloudLayers? {
        let points = hours.compactMap { hour in hour.clouds.map { (hour.time, $0) } }.sorted { $0.0 < $1.0 }
        guard let after = points.firstIndex(where: { $0.0 >= date }) else { return nil }
        let (afterTime, afterClouds) = points[after]
        if afterTime == date || after == 0 {
            return afterTime.timeIntervalSince(date) <= 3600 ? afterClouds : nil
        }
        let (beforeTime, beforeClouds) = points[after - 1]
        let span = afterTime.timeIntervalSince(beforeTime)
        guard span > 0, span <= 3 * 3600 else { return nil }
        let t = date.timeIntervalSince(beforeTime) / span
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        let visibility: Double? = switch (beforeClouds.visibilityMeters, afterClouds.visibilityMeters) {
        case let (.some(a), .some(b)): lerp(a, b)
        case let (a, b): a ?? b
        }
        return CloudLayers(low: lerp(beforeClouds.low, afterClouds.low), mid: lerp(beforeClouds.mid, afterClouds.mid),
                           high: lerp(beforeClouds.high, afterClouds.high), visibilityMeters: visibility)
    }

    // MARK: Notification

    /// Avance de la notification sur le coucher, et marge pour l'envoyer encore si Totem était occupé.
    static let notificationLead: TimeInterval = 60 * 60
    static let notificationLateWindow: TimeInterval = 30 * 60

    /// Vrai s'il faut prévenir l'iPhone maintenant : réglage actif, ciel flamboyant (pas seulement beau), une heure
    /// avant le coucher (au plus une demi-heure de retard), une seule fois par jour.
    static func shouldNotify(sky: SunsetSky?, now: Date, enabled: Bool, lastNotifiedDay: Date?, isGoodNight: Bool,
                             time: TimeContext) -> Bool {
        guard enabled, !isGoodNight, let sky, sky.score >= fieryThreshold else { return false }
        guard time.isSameDay(sky.sunset, now) else { return false }
        let start = sky.sunset.addingTimeInterval(-notificationLead)
        guard now >= start, now < start.addingTimeInterval(notificationLateWindow) else { return false }
        if let lastNotifiedDay, time.isSameDay(lastNotifiedDay, now) { return false }
        return true
    }

    static func message(_ sky: SunsetSky, format: FrenchFormat) -> PushMessage {
        PushMessage(title: sky.quality.headline,
                    body: "Coucher à \(format.clock(sky.sunset)). \(sky.detail).",
                    tags: ["sunrise"], tag: "ciel-du-soir")
    }

    private static func clamp(_ percent: Double) -> Double {
        percent.isFinite ? min(100, max(0, percent)) : 0
    }
}
