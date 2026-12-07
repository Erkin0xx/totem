import Foundation

/// Lever et coucher du soleil d'un jour, avec leur provenance.
struct SunTimes: Hashable, Sendable {
    enum Source: Hashable, Sendable {
        /// `daily.sunrise` et `daily.sunset` d'Open-Meteo, cache compris.
        case weather
        /// Calcul local, avant le premier appel réussi à Open-Meteo.
        case computed
        /// Heures fixes, si même le calcul échoue (latitude polaire ou coordonnées absurdes).
        case fixed
    }

    var sunrise: Date
    var sunset: Date
    var source: Source

    func isDark(at date: Date, marginBeforeSunset: TimeInterval = 0) -> Bool {
        date < sunrise || date >= sunset.addingTimeInterval(-marginBeforeSunset)
    }

    /// Heures de la météo si elles couvrent ce jour, sinon calcul local pour les coordonnées de la maison.
    static func resolve(for date: Date, forecast: [DayForecast], coordinates: Coordinates, time: TimeContext) -> SunTimes {
        if let day = forecast.first(where: { time.isSameDay($0.date, date) }),
           let sunrise = day.sunrise, let sunset = day.sunset, sunset > sunrise {
            return SunTimes(sunrise: sunrise, sunset: sunset, source: .weather)
        }
        if let computed = SolarCalculator.sunTimes(on: date, at: coordinates, time: time) {
            return computed
        }
        return SunTimes(sunrise: time.date(on: date, at: WallClock(hour: 7, minute: 30)),
                        sunset: time.date(on: date, at: WallClock(hour: 19, minute: 0)), source: .fixed)
    }
}

/// Lever et coucher du soleil par l'algorithme de la NOAA (précision de l'ordre de la minute aux latitudes moyennes).
/// Sert de repli tant qu'Open-Meteo n'a jamais répondu : une installation hors ligne a quand même une courbe juste.
enum SolarCalculator {
    /// Réfraction atmosphérique et demi-diamètre du soleil.
    private static let zenith = 90.833

    static func sunTimes(on date: Date, at coordinates: Coordinates, time: TimeContext) -> SunTimes? {
        let parts = time.calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day,
              let sunrise = event(year: year, month: month, day: day, coordinates: coordinates, rising: true),
              let sunset = event(year: year, month: month, day: day, coordinates: coordinates, rising: false),
              sunset > sunrise else { return nil }
        return SunTimes(sunrise: sunrise, sunset: sunset, source: .computed)
    }

    private static func event(year: Int, month: Int, day: Int, coordinates: Coordinates, rising: Bool) -> Date? {
        let julianDay = julian(year: year, month: month, day: day)
        var minutes = 720.0
        // Trois passes : la position du soleil est recalculée à l'heure trouvée.
        for _ in 0..<3 {
            guard let next = utcMinutes(julianDay: julianDay, guess: minutes, coordinates: coordinates, rising: rising) else {
                return nil
            }
            minutes = next
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let midnight = utc.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        return midnight.addingTimeInterval(minutes * 60)
    }

    private static func julian(year: Int, month: Int, day: Int) -> Double {
        var y = year, m = month
        if m <= 2 { y -= 1; m += 12 }
        let a = y / 100
        let b = 2 - a + a / 4
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(day + b) - 1524.5
    }

    private static func utcMinutes(julianDay: Double, guess: Double, coordinates: Coordinates, rising: Bool) -> Double? {
        let t = (julianDay + guess / 1440 - 2_451_545) / 36_525
        let meanLongitude = (280.46646 + t * (36_000.76983 + 0.0003032 * t)).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = 357.52911 + t * (35_999.05029 - 0.0001537 * t)
        let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let m = radians(meanAnomaly)
        let center = sin(m) * (1.914602 - t * (0.004817 + 0.000014 * t)) + sin(2 * m) * (0.019993 - 0.000101 * t)
            + sin(3 * m) * 0.000289
        let omega = radians(125.04 - 1934.136 * t)
        let apparentLongitude = meanLongitude + center - 0.00569 - 0.00478 * sin(omega)
        let meanObliquity = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliquity = meanObliquity + 0.00256 * cos(omega)
        let declination = asin(sin(radians(obliquity)) * sin(radians(apparentLongitude)))
        let y = pow(tan(radians(obliquity) / 2), 2)
        let l0 = radians(meanLongitude)
        let equationOfTime = 4 * degrees(y * sin(2 * l0) - 2 * eccentricity * sin(m)
            + 4 * eccentricity * y * sin(m) * cos(2 * l0) - 0.5 * y * y * sin(4 * l0) - 1.25 * eccentricity * eccentricity * sin(2 * m))
        let latitude = radians(coordinates.latitude)
        let cosHourAngle = cos(radians(zenith)) / (cos(latitude) * cos(declination)) - tan(latitude) * tan(declination)
        // Jour ou nuit polaire : pas de lever ni de coucher ce jour-là.
        guard (-1...1).contains(cosHourAngle) else { return nil }
        let hourAngle = degrees(acos(cosHourAngle))
        let shift = rising ? coordinates.longitude + hourAngle : coordinates.longitude - hourAngle
        let result = 720 - 4 * shift - equationOfTime
        return result.isFinite ? result : nil
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    private static func degrees(_ radians: Double) -> Double { radians * 180 / .pi }
}
