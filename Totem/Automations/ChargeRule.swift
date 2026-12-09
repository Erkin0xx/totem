import Foundation

/// État de la prise Hue du chargeur, vu depuis le service Hue.
enum PlugStatus: Hashable, Sendable {
    case notConfigured
    /// Pont non relié, prise absente ou injoignable.
    case unavailable(String)
    case ready(isOn: Bool)
}

enum ChargeAlert: String, Hashable, Sendable, Codable {
    /// Il faudrait basculer la prise mais elle ne répond pas (pont, Zigbee, prise retirée).
    case plugUnreachable
    /// La commande est partie mais l'iPad ne l'a pas suivie (toujours en charge après coupure, ou l'inverse).
    case noReaction
    /// Prise allumée, batterie basse, et l'iPad ne charge pas.
    case notCharging
}

/// Mémoire de la règle de charge. Gardée en mémoire et persistée avec l'état des automatisations.
struct ChargeState: Codable, Hashable, Sendable {
    /// Dernière commande envoyée à la prise, en attente de vérification.
    var pendingOn: Bool?
    var commandedAt: Date?
    var lastAlert: ChargeAlert?
    var lastAlertAt: Date?
    /// Début de la période où il fallait basculer la prise sans pouvoir la joindre.
    var unreachableSince: Date?
    /// Tics consécutifs « prise allumée, batterie basse, iPad pas en charge ».
    var notChargingTicks = 0

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pendingOn = c.value(.pendingOn, default: nil)
        commandedAt = c.value(.commandedAt, default: nil)
        lastAlert = c.value(.lastAlert, default: nil)
        lastAlertAt = c.value(.lastAlertAt, default: nil)
        unreachableSince = c.value(.unreachableSince, default: nil)
        notChargingTicks = c.value(.notChargingTicks, default: 0)
    }
}

enum ChargeDecision: Hashable, Sendable {
    case none
    case setPlug(on: Bool)
    case alert(ChargeAlert)
}

/// Batterie de l'iPad sur une prise Hue : coupure au seuil haut, remise sous tension au seuil bas.
///
/// Hystérésis : entre les deux seuils la prise ne bouge pas. iOS donne la batterie par pas de 5 % :
/// avec 80 et 30 % la bascule a lieu à la lecture de 80 % et de 30 % exactement.
/// Une commande est vérifiée `reactionDelay` plus tard sur l'état de charge de l'iPad ; une prise injoignable
/// a le même délai de grâce (un pont qui redémarre, un Zigbee capricieux) ; une même alerte n'est renvoyée
/// qu'après `alertRepeat`. Sans prise choisie, rien n'est envoyé : l'état le dit dans les Réglages.
enum ChargeRule {
    static let reactionDelay: TimeInterval = 3 * 60
    static let alertRepeat: TimeInterval = 6 * 3600

    static func decide(levelPercent: Int?, isPluggedIn: Bool?, plug: PlugStatus, settings: AutomationSettings,
                       state: inout ChargeState, now: Date) -> ChargeDecision {
        guard settings.batteryManagementEnabled, let level = levelPercent, let isPluggedIn else { return .none }
        // Remis à zéro à chaque tic, repris seulement si le constat se répète juste après.
        let notChargingTicks = state.notChargingTicks
        state.notChargingTicks = 0

        if let pending = state.pendingOn, let commandedAt = state.commandedAt {
            if pending == isPluggedIn {
                state.pendingOn = nil
                state.commandedAt = nil
                state.lastAlert = nil
                state.unreachableSince = nil
            } else if now.timeIntervalSince(commandedAt) >= reactionDelay {
                state.pendingOn = nil
                state.commandedAt = nil
                return alert(.noReaction, state: &state, now: now)
            } else {
                return .none
            }
        }

        let stop = settings.chargeStopPercent
        let start = min(settings.chargeStartPercent, stop - 5)
        let wantsOff = level >= stop
        let wantsOn = level <= start
        guard wantsOff || wantsOn else {
            state.unreachableSince = nil
            if case .ready = plug, state.lastAlert == .plugUnreachable { state.lastAlert = nil }
            return .none
        }

        switch plug {
        case .notConfigured:
            return .none
        case .unavailable:
            // La prise ne compte que si l'iPad n'est pas déjà dans l'état voulu.
            guard wantsOff ? isPluggedIn : !isPluggedIn else {
                state.unreachableSince = nil
                return .none
            }
            return unreachable(state: &state, now: now)
        case .ready(let isOn):
            if state.lastAlert == .plugUnreachable { state.lastAlert = nil }
            if wantsOff, isOn {
                return command(on: false, state: &state, now: now)
            }
            if wantsOn, !isOn {
                return command(on: true, state: &state, now: now)
            }
            if wantsOn, isOn, !isPluggedIn {
                // Deux tics de suite : la prise rétablie juste après une scène de sa pièce laisse l'iPad un
                // instant hors charge, ce n'est pas une panne.
                state.notChargingTicks = notChargingTicks + 1
                guard state.notChargingTicks >= 2 else { return .none }
                return alert(.notCharging, state: &state, now: now)
            }
            return .none
        }
    }

    /// Une commande a échoué (pont injoignable au moment de l'envoi).
    static func commandFailed(state: inout ChargeState, now: Date) -> ChargeDecision {
        state.pendingOn = nil
        state.commandedAt = nil
        return unreachable(state: &state, now: now)
    }

    private static func unreachable(state: inout ChargeState, now: Date) -> ChargeDecision {
        let since = state.unreachableSince ?? now
        state.unreachableSince = since
        guard now.timeIntervalSince(since) >= reactionDelay else { return .none }
        return alert(.plugUnreachable, state: &state, now: now)
    }

    private static func command(on: Bool, state: inout ChargeState, now: Date) -> ChargeDecision {
        state.pendingOn = on
        state.commandedAt = now
        return .setPlug(on: on)
    }

    private static func alert(_ kind: ChargeAlert, state: inout ChargeState, now: Date) -> ChargeDecision {
        if state.lastAlert == kind, let at = state.lastAlertAt, now.timeIntervalSince(at) < alertRepeat {
            return .none
        }
        state.lastAlert = kind
        state.lastAlertAt = now
        return .alert(kind)
    }

    /// Pourcentage affiché par iOS, nil si la batterie est illisible (simulateur : -1).
    static func percent(_ level: Double?) -> Int? {
        guard let level, level >= 0, level <= 1 else { return nil }
        return Int((level * 100).rounded())
    }
}
