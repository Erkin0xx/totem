import Foundation

/// Congés décomptés : les RTT et les CP. JTT et Limoges ne se décomptent pas.
enum LeaveKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case rtt, cp

    var id: String { rawValue }

    var status: DayStatusKind {
        switch self {
        case .rtt: .rtt
        case .cp: .cp
        }
    }

    var title: String { status.title }
}

/// Période de référence d'un compteur.
enum LeavePeriodKind: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Du 1er janvier au 31 décembre.
    case calendarYear
    /// Du 1er juin au 31 mai, la période légale des CP.
    case juneToMay

    var id: String { rawValue }

    var label: String {
        switch self {
        case .calendarYear: "Année civile"
        case .juneToMay: "1er juin au 31 mai"
        }
    }
}

/// Droits d'un compteur, saisis une fois dans les Réglages. En jours, demi-journées possibles.
struct LeaveAllowance: Codable, Equatable, Sendable {
    /// Droits acquis sur la période (par exemple 20 RTT, 25 CP).
    var entitlement: Double = 0
    /// Solde initial : report de la période précédente, ajouté aux droits.
    var carryOver: Double = 0
    /// Jours déjà pris sur la période sans trace dans l'agenda (avant le suivi par Totem).
    var takenOutsideAgenda: Double = 0
    var period: LeavePeriodKind = .calendarYear

    init(entitlement: Double = 0, carryOver: Double = 0, takenOutsideAgenda: Double = 0,
         period: LeavePeriodKind = .calendarYear) {
        self.entitlement = entitlement
        self.carryOver = carryOver
        self.takenOutsideAgenda = takenOutsideAgenda
        self.period = period
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entitlement = c.value(.entitlement, default: 0)
        carryOver = c.value(.carryOver, default: 0)
        takenOutsideAgenda = c.value(.takenOutsideAgenda, default: 0)
        period = c.value(.period, default: .calendarYear)
    }

    var total: Double { entitlement + carryOver }
    var isConfigured: Bool { total > 0 }
}

/// Site surveillé, en HTTPS.
struct MonitoredSite: Codable, Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    var url: URL

    init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: UUID())
        url = try c.decode(URL.self, forKey: .url)
    }

    /// Nom affiché : l'hôte sans « www. ».
    var label: String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Réglages du lot Travail : compteurs de congés, sites surveillés et lampe d'alerte.
struct WorkSettings: Codable, Equatable, Sendable {
    var rtt = LeaveAllowance(period: .calendarYear)
    var cp = LeaveAllowance(period: .juneToMay)
    var sites: [MonitoredSite] = []
    /// Lampe qui passe au rouge quand un site tombe. Jamais la prise du chargeur.
    var alertLightId: String?
    var checkMinutes: Int = SitePolicy.defaultCheckMinutes

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rtt = c.value(.rtt, default: LeaveAllowance(period: .calendarYear))
        cp = c.value(.cp, default: LeaveAllowance(period: .juneToMay))
        sites = c.value(.sites, default: [])
        alertLightId = c.value(.alertLightId, default: nil)
        checkMinutes = c.value(.checkMinutes, default: SitePolicy.defaultCheckMinutes)
    }

    func allowance(_ kind: LeaveKind) -> LeaveAllowance {
        switch kind {
        case .rtt: rtt
        case .cp: cp
        }
    }
}
