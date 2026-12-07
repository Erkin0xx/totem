import Foundation

/// Luminosité de l'écran au fil de la journée : pleine le jour, basse la nuit, avec un fondu
/// centré sur le lever et sur le coucher du soleil.
enum BrightnessCurve {
    /// Écart en dessous duquel on ne touche pas l'écran : un réglage fait à la main tient tant que la courbe ne bouge pas.
    static let step = 0.01

    static func level(at date: Date, sun: SunTimes, day: Double, night: Double, transitionMinutes: Int) -> Double {
        let day = clamp(day), night = clamp(night)
        let daylight = sun.sunset.timeIntervalSince(sun.sunrise)
        let half = min(Double(max(0, transitionMinutes)) * 30, daylight / 2)
        guard half > 0 else {
            return date >= sun.sunrise && date < sun.sunset ? day : night
        }
        let dawnStart = sun.sunrise.addingTimeInterval(-half)
        let duskStart = sun.sunset.addingTimeInterval(-half)
        let value: Double
        if date < dawnStart {
            value = night
        } else if date < sun.sunrise.addingTimeInterval(half) {
            value = night + (day - night) * smoothstep(date.timeIntervalSince(dawnStart) / (2 * half))
        } else if date < duskStart {
            value = day
        } else if date < sun.sunset.addingTimeInterval(half) {
            value = day + (night - day) * smoothstep(date.timeIntervalSince(duskStart) / (2 * half))
        } else {
            value = night
        }
        return (value * 100).rounded() / 100
    }

    /// Vrai s'il faut écrire la nouvelle valeur : la cible a bougé depuis la dernière écriture.
    static func shouldApply(target: Double, lastApplied: Double?) -> Bool {
        guard let lastApplied else { return true }
        return abs(target - lastApplied) >= step - 1e-9
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    private static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
}

/// Écran noir en absence.
///
/// Au départ, l'écran devient noir. Un toucher le rallume (la vue noire se lève d'elle-même) ;
/// s'il n'y a plus d'interaction pendant `relockMinutes`, il redevient noir tant que la maison est vide.
/// À l'arrivée, il se rallume.
enum BlackoutRule {
    /// Vrai s'il faut assombrir l'écran maintenant.
    static func shouldTurnBlack(presence: PresenceState, enabled: Bool, isBlackout: Bool, absentSince: Date?,
                                lastInteraction: Date, now: Date, relockMinutes: Int) -> Bool {
        guard enabled, presence == .absent, !isBlackout else { return false }
        if lastInteraction <= (absentSince ?? .distantPast) { return true }
        return now.timeIntervalSince(lastInteraction) >= Double(max(1, relockMinutes)) * 60
    }
}
