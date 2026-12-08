import Foundation

/// Position du soleil sur l'arc de l'accueil : une demi-ellipse du lever (à gauche) au coucher (à droite).
enum SunArcRules {
    /// Fraction du trajet entre le lever et le coucher, de 0 à 1 ; nil la nuit ou si les heures sont incohérentes.
    static func progress(now: Date, sunrise: Date?, sunset: Date?) -> Double? {
        guard let sunrise, let sunset, sunset > sunrise, now >= sunrise, now <= sunset else { return nil }
        return now.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise)
    }

    /// Point de l'arc pour une fraction, dans un repère unité : x de 0 (lever) à 1 (coucher),
    /// y de 0 (horizon) à 1 (sommet). Le soleil va à vitesse d'angle constante, comme dans le ciel.
    static func point(progress: Double) -> (x: Double, y: Double) {
        let angle = Double.pi * min(1, max(0, progress))
        return ((1 - cos(angle)) / 2, sin(angle))
    }

    /// Prochain lever après `now`, parmi les levers connus (aujourd'hui, demain...). Sert quand le soleil est couché.
    static func nextSunrise(now: Date, sunrises: [Date]) -> Date? {
        sunrises.filter { $0 > now }.min()
    }
}
