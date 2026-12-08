import Foundation

/// Probabilité de pluie d'une heure ou d'un jour de prévision : affichée seulement quand elle compte.
enum RainChance {
    /// En dessous, la probabilité ne change rien à la journée et n'est pas affichée.
    static let threshold = 30

    static func shown(_ probability: Int?) -> Int? {
        guard let probability, probability >= threshold else { return nil }
        return min(100, probability)
    }
}

/// Ce que VoiceOver dit des pictos de la page Météo : chaque picto a son libellé complet.
enum WeatherSpeech {
    /// « Maintenant 9°, nuageux, maximum 11°, minimum 5° ».
    static func current(temperatureC: Double, code: Int, day: DayForecast?, format: FrenchFormat) -> String {
        var text = "Maintenant \(format.temperature(temperatureC)), \(WeatherCode.label(code).lowercased())"
        if let day {
            text += ", maximum \(format.temperature(day.maxC)), minimum \(format.temperature(day.minC))"
        }
        return text
    }

    /// « Qualité de l'air : moyen, indice 32 ».
    static func air(_ level: AirQualityLevel, aqi: Int?) -> String {
        var text = "Qualité de l'air : \(level.label.lowercased())"
        if let aqi { text += ", indice \(aqi)" }
        return text
    }

    /// « Pollen : aulne, risque modéré », plusieurs pollens séparés par un point-virgule.
    static func pollens(_ pollens: [PollenLevel]) -> String {
        "Pollen : " + pollens.map { "\($0.kind.label.lowercased()), risque \($0.risk.label.lowercased())" }
            .joined(separator: " ; ")
    }

    /// « 20 h 45 : 0,4 mm ».
    static func rainSlot(_ slot: RainSlot, format: FrenchFormat) -> String {
        "\(format.spokenClock(slot.start)) : \(format.decimal(slot.precipitationMm)) mm"
    }

    /// « 14 h, 9°, nuageux, pluie 40 % » ; la probabilité seulement quand elle compte.
    static func hour(_ hour: HourForecast, format: FrenchFormat) -> String {
        var text = "\(format.spokenClock(hour.time)), \(format.temperature(hour.temperatureC)), "
            + WeatherCode.label(hour.weatherCode).lowercased()
        if let chance = RainChance.shown(hour.precipitationProbability) {
            text += ", pluie \(format.percent(Double(chance)))"
        }
        return text
    }

    /// « Demain, pluie, de 6° à 12°, pluie 70 % ».
    static func day(_ day: DayForecast, now: Date, format: FrenchFormat) -> String {
        var text = "\(format.relativeDay(day.date, now: now)), \(WeatherCode.label(day.weatherCode).lowercased()), "
            + "de \(format.temperature(day.minC)) à \(format.temperature(day.maxC))"
        if let chance = RainChance.shown(day.precipitationProbabilityMax) {
            text += ", pluie \(format.percent(Double(chance)))"
        }
        return text
    }

    /// « Lever à 8 h 14, coucher à 17 h 21, beau coucher de soleil ».
    static func sun(sunrise: Date, sunset: Date, sunsetQuality: SunsetQuality?, format: FrenchFormat) -> String {
        var text = "Lever à \(format.spokenClock(sunrise)), coucher à \(format.spokenClock(sunset))"
        if let sunsetQuality { text += ", \(sunsetQuality.headline.lowercased())" }
        return text
    }
}

extension HomeAirBadges {
    /// Pollens à partir d'un risque modéré, du plus gênant au moins gênant (page Météo).
    static func pollens(_ air: AirQuality?) -> [PollenLevel] {
        air?.notablePollens.filter { $0.risk >= .moderate } ?? []
    }
}

/// Étincelle à côté du coucher sur l'arc de la page Météo : seulement si le ciel promet un beau coucher et que
/// l'arc montre bien ce coucher-là (la nuit, l'arc passe au lendemain avant que le ciel du soir ne bascule).
enum SunsetSparkle {
    static func isShown(sky: SunsetSky?, displayedSunset: Date?) -> Bool {
        guard let sky, let displayedSunset else { return false }
        return sky.quality >= .nice && sky.sunset == displayedSunset
    }
}
