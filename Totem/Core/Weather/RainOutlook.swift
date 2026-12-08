import Foundation

/// Pluie dans l'heure, tirée des quarts d'heure `minutely_15`.
///
/// Règle :
/// - un quart d'heure est pluvieux à partir de 0,1 mm (le plus petit cumul qu'Open-Meteo publie) ;
/// - si le quart d'heure en cours est pluvieux : pluie en cours ;
/// - sinon, le premier quart d'heure pluvieux qui commence dans les 60 minutes : pluie à partir de son début,
///   arrondi aux 5 minutes inférieures (« 9:05 » plutôt que « 9:07 », pour l'accueil comme pour la page) ;
///   s'il tombe alors dans les 5 minutes en cours, la pluie compte comme en cours ;
/// - sinon rien ;
/// - des données de plus de 30 minutes ne disent plus rien de fiable sur l'heure qui vient : rien.
enum RainOutlook: Hashable, Sendable {
    case ongoing
    case startsAt(Date)

    static let thresholdMm = 0.1
    static let horizon: TimeInterval = 60 * 60
    static let maxDataAge: TimeInterval = 30 * 60
    static let rounding: TimeInterval = 5 * 60

    /// Arrondi aux 5 minutes inférieures, secondes comprises. Le calcul sur l'heure universelle vaut pour tout
    /// fuseau dont le décalage est un multiple de 5 minutes, soit tous les fuseaux actuels.
    static func roundedDown(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / rounding).rounded(.down) * rounding)
    }

    /// Début de la pluie ; `now` si elle tombe déjà.
    func start(now: Date) -> Date {
        switch self {
        case .ongoing: now
        case .startsAt(let date): date
        }
    }

    /// Libellé parlé (VoiceOver) : « Pluie en cours », « Pluie à 9 h 05 ».
    func text(format: FrenchFormat) -> String {
        switch self {
        case .ongoing: "Pluie en cours"
        case .startsAt(let date): "Pluie à \(format.spokenClock(date))"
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
        let start = roundedDown(next.start)
        return start > now ? .startsAt(start) : .ongoing
    }
}
