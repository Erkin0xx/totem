import Foundation

/// Pluie dans l'heure, tirée des quarts d'heure `minutely_15`.
///
/// Règle :
/// - un quart d'heure est pluvieux à partir de 0,1 mm (le plus petit cumul qu'Open-Meteo publie) ;
/// - si le quart d'heure en cours est pluvieux : pluie en cours ;
/// - sinon, le premier quart d'heure pluvieux qui commence dans les 60 minutes : pluie à partir de son début
///   (une heure ronde au quart d'heure, que l'accueil affiche telle quelle) ;
/// - sinon rien ;
/// - des données de plus de 30 minutes ne disent plus rien de fiable sur l'heure qui vient : rien.
enum RainOutlook: Hashable, Sendable {
    case ongoing
    case startsAt(Date)

    static let thresholdMm = 0.1
    static let horizon: TimeInterval = 60 * 60
    static let maxDataAge: TimeInterval = 30 * 60

    /// Début de la pluie ; `now` si elle tombe déjà.
    func start(now: Date) -> Date {
        switch self {
        case .ongoing: now
        case .startsAt(let date): date
        }
    }

    func text(format: FrenchFormat) -> String {
        switch self {
        case .ongoing: "Pluie en cours"
        case .startsAt(let date): "Pluie à \(format.clock(date))"
        }
    }

    static func evaluate(_ nowcast: RainNowcast?, now: Date) -> RainOutlook? {
        guard let nowcast, now.timeIntervalSince(nowcast.fetchedAt) <= maxDataAge else { return nil }
        let slots = nowcast.slots.sorted { $0.start < $1.start }
        if slots.contains(where: { $0.start <= now && now < $0.end && $0.precipitationMm >= thresholdMm }) {
            return .ongoing
        }
        guard let next = slots.first(where: {
            $0.start > now && $0.start.timeIntervalSince(now) <= horizon && $0.precipitationMm >= thresholdMm
        }) else { return nil }
        return .startsAt(next.start)
    }
}
