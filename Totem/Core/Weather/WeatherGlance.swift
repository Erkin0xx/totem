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
    /// « Maintenant 9°, nuageux, ressenti 7°, maximum 11°, minimum 5° ».
    static func current(temperatureC: Double, code: Int, apparentC: Double? = nil, day: DayForecast?,
                        format: FrenchFormat) -> String {
        var text = "Maintenant \(format.temperature(temperatureC)), \(WeatherCode.label(code).lowercased())"
        if let apparentC { text += ", ressenti \(format.temperature(apparentC))" }
        if let day {
            text += ", maximum \(format.temperature(day.maxC)), minimum \(format.temperature(day.minC))"
        }
        return text
    }

    /// « 20 h 45 : 0,4 mm ».
    static func rainSlot(_ slot: RainSlot, format: FrenchFormat) -> String {
        "\(format.spokenClock(slot.start)) : \(format.decimal(slot.precipitationMm)) mm"
    }

    /// « 14 h, 9°, nuageux, pluie 40 % », « Demain 2 h, 7°, couvert » après minuit ; la probabilité seulement
    /// quand elle compte.
    static func hour(_ hour: HourForecast, now: Date, format: FrenchFormat) -> String {
        let clock = format.spokenClock(hour.time)
        let when = format.time.daysBetween(now, hour.time) == 1 ? "Demain \(clock)" : clock
        return conditions(when: when, temperatureC: hour.temperatureC, code: hour.weatherCode,
                          probability: hour.precipitationProbability, format: format)
    }

    /// Colonne « Maint. » : conditions actuelles, probabilité de l'heure en cours. « Maintenant, 9°, nuageux,
    /// pluie 40 % ».
    static func currentHour(temperatureC: Double, code: Int, probability: Int?, format: FrenchFormat) -> String {
        conditions(when: "Maintenant", temperatureC: temperatureC, code: code, probability: probability, format: format)
    }

    private static func conditions(when: String, temperatureC: Double, code: Int, probability: Int?,
                                   format: FrenchFormat) -> String {
        var text = "\(when), \(format.temperature(temperatureC)), " + WeatherCode.label(code).lowercased()
        if let chance = RainChance.shown(probability) {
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

    /// « Lever à 8 h 14, coucher à 17 h 21, beau coucher de soleil » ; « Demain, lever à … » quand l'arc montre
    /// le lendemain (le soir, après le coucher).
    static func sun(sunrise: Date, sunset: Date, sunsetQuality: SunsetQuality?, isTomorrow: Bool = false,
                    format: FrenchFormat) -> String {
        let times = "lever à \(format.spokenClock(sunrise)), coucher à \(format.spokenClock(sunset))"
        var text = isTomorrow ? "Demain, \(times)" : times.prefix(1).uppercased() + times.dropFirst()
        if let sunsetQuality { text += ", \(sunsetQuality.headline.lowercased())" }
        return text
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
