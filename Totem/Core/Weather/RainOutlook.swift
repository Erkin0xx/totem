import Foundation

/// Pluie dans l'heure, tirée des quarts d'heure `minutely_15`.
///
/// Règle :
/// - un quart d'heure est pluvieux à partir de 0,1 mm (le plus petit cumul qu'Open-Meteo publie) ;
/// - si le quart d'heure en cours est pluvieux : « Pluie en cours » ;
/// - sinon, le premier quart d'heure pluvieux qui commence dans les 60 minutes : « Pluie dans N min »,
///   N arrondi aux 5 minutes les plus proches, au moins 5 ;
/// - sinon rien ;
/// - des données de plus de 30 minutes ne disent plus rien de fiable sur l'heure qui vient : rien.
enum RainOutlook: Hashable, Sendable {
    case ongoing
    case startsIn(minutes: Int)

    static let thresholdMm = 0.1
    static let horizon: TimeInterval = 60 * 60
    static let maxDataAge: TimeInterval = 30 * 60

    var text: String {
        switch self {
        case .ongoing: "Pluie en cours"
        case .startsIn(let minutes): "Pluie dans \(minutes) min"
        }
    }

    /// Valeur courte pour une pilule : « 20 min » ou « En cours ».
    var shortText: String {
        switch self {
        case .ongoing: "En cours"
        case .startsIn(let minutes): "\(minutes) min"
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
        let minutes = next.start.timeIntervalSince(now) / 60
        return .startsIn(minutes: max(5, Int(jsRound(minutes / 5)) * 5))
    }
}
