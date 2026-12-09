import Foundation

/// État d'un service tel que les Réglages le montrent.
struct ServiceStatus: Equatable, Sendable {
    var mode: ServiceMode
    var health: ServiceHealth

    /// Un service réel qui ne va pas. Le chargement n'en est pas un, la démo non plus : ses données sont factices
    /// mais rien n'est cassé.
    var hasIssue: Bool {
        guard mode == .live else { return false }
        switch health {
        case .ok, .loading: return false
        case .notConfigured, .degraded, .unavailable: return true
        }
    }
}

/// Résumé de la ligne État, en tête de la barre latérale des Réglages (décision 027).
struct SettingsStatusSummary: Equatable, Sendable {
    var issueCount: Int
    var isAllDemo: Bool

    var hasIssues: Bool { issueCount > 0 }

    /// « 2 à vérifier », « Démo » si tout tourne en démo, rien quand tout va bien : rien n'apparaît pour dire que
    /// tout va bien.
    var label: String? {
        if issueCount > 0 { return "\(issueCount) à vérifier" }
        return isAllDemo ? "Démo" : nil
    }
}

enum SettingsStatusRules {
    /// Les services réels en panne, plus la signature qui expire bientôt (bandeau des deux derniers jours).
    static func summary(_ statuses: [ServiceStatus], signingWarns: Bool) -> SettingsStatusSummary {
        let issues = statuses.filter(\.hasIssue).count + (signingWarns ? 1 : 0)
        let allDemo = !statuses.isEmpty && statuses.allSatisfy { $0.mode == .demo }
        return SettingsStatusSummary(issueCount: issues, isAllDemo: allDemo)
    }

    /// Interrupteur général « Données de démonstration » : allumé si tous les services qui ont une version réelle
    /// sont en démo. Ceux qui n'en ont pas (Santé, HomeKit sans signature payante) y restent quoi qu'il arrive et
    /// ne comptent pas, sinon l'interrupteur ne pourrait jamais refléter « tout en réel ».
    static func isDemoEverywhere(_ domains: [DomainModeChoice]) -> Bool {
        !domains.isEmpty && domains.filter(\.isLiveAvailable).allSatisfy { $0.requested == .demo }
    }

    /// Mode à demander pour un domaine quand l'interrupteur général bascule. En réel, un domaine dont la version
    /// réelle n'existe pas (ou n'est pas signable) garde la démo.
    static func modeForAll(demo: Bool, isLiveAvailable: Bool) -> ServiceMode {
        demo || !isLiveAvailable ? .demo : .live
    }
}

/// Mode demandé pour un domaine, et s'il peut tourner en réel dans ce build.
struct DomainModeChoice: Equatable, Sendable {
    var requested: ServiceMode
    var isLiveAvailable: Bool

    /// Ce qui tourne vraiment : sans version réelle, la démo, quel que soit le mode demandé.
    var effective: ServiceMode { isLiveAvailable ? requested : .demo }
}
