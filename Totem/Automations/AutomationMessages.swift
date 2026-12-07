import Foundation

/// Messages ntfy propres aux automatisations ; « Lampes oubliées » vient de `NotificationMessages`.
/// Aucun secret : le sujet ntfy est lisible de quiconque le connaît (décision 007).
enum AutomationMessages {
    static func morningReminder(_ items: [String]) -> NtfyMessage {
        NtfyMessage(title: "Pense-bête", body: items.map { "- \($0)" }.joined(separator: "\n"), tags: ["memo"])
    }

    static func chargeAlert(_ alert: ChargeAlert, percent: Int?, plugName: String?) -> NtfyMessage {
        let plug = plugName ?? "La prise du chargeur"
        let level = percent.map { " L'iPad est à \($0)\u{00A0}%." } ?? ""
        let body: String = switch alert {
        case .plugUnreachable: "\(plug) ne répond pas : Totem ne peut plus gérer la charge.\(level)"
        case .noReaction: "\(plug) a reçu la commande mais l'iPad n'a pas suivi.\(level)"
        case .notCharging: "\(plug) est allumée mais l'iPad ne charge pas.\(level)"
        }
        return NtfyMessage(title: "Charge de l'iPad", body: body, priority: .high, tags: ["battery"])
    }
}

extension ChargeAlert {
    var label: String {
        switch self {
        case .plugUnreachable: "Prise injoignable"
        case .noReaction: "La prise ne réagit pas"
        case .notCharging: "L'iPad ne charge pas"
        }
    }
}
