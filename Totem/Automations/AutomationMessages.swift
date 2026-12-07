import Foundation

/// Messages ntfy des automatisations. Aucun secret : le sujet ntfy est lisible de quiconque le connaît.
///
/// Provisoire : le lot Écrans livre la fonction commune « Lampes oubliées » ; l'orchestrateur
/// rebranchera `forgottenLights` dessus après fusion.
enum AutomationMessages {
    /// Le bouton ouvre un raccourci iPhone qui appelle la RPC `request_all_off` avec son propre jeton.
    static let turnOffShortcut = URL(string: "shortcuts://run-shortcut?name=Totem%20%C3%89teindre")!

    static func forgottenLights(_ names: [String]) -> NtfyMessage {
        let list = names.count > 6 ? names.prefix(5).joined(separator: ", ") + " et \(names.count - 5) autres"
                                   : names.joined(separator: ", ")
        let body = names.count == 1 ? "\(list) est encore allumée." : "Encore allumées : \(list)."
        return NtfyMessage(title: "Lampes oubliées", body: body, priority: .high, tags: ["bulb"],
                           actions: [NtfyAction(kind: .view, label: "Éteindre", url: turnOffShortcut)])
    }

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
