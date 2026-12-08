import Foundation

extension DayStatusKind {
    /// RTT et CP : des droits, des demi-journées possibles. JTT et Limoges : un simple compte, quota facultatif.
    var isLeave: Bool { self == .rtt || self == .cp }
}

/// Droits d'un compteur RTT ou CP pour l'année civile, saisis dans les Réglages. Demi-journées possibles.
struct LeaveAllowance: Codable, Equatable, Sendable {
    /// Droits de l'année (par exemple 20 RTT, 25 CP).
    var entitlement: Double = 0
    /// Report de l'année précédente, saisi à la main, ajouté aux droits.
    var carryOver: Double = 0
    /// Jours déjà pris dans l'année sans trace dans l'agenda.
    var takenOutsideAgenda: Double = 0

    init(entitlement: Double = 0, carryOver: Double = 0, takenOutsideAgenda: Double = 0) {
        self.entitlement = entitlement
        self.carryOver = carryOver
        self.takenOutsideAgenda = takenOutsideAgenda
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entitlement = c.value(.entitlement, default: 0)
        carryOver = c.value(.carryOver, default: 0)
        takenOutsideAgenda = c.value(.takenOutsideAgenda, default: 0)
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

/// Réglages du lot Travail : compteurs des statuts et sites surveillés.
struct WorkSettings: Codable, Equatable, Sendable {
    var rtt = LeaveAllowance()
    var cp = LeaveAllowance()
    /// Quota annuel facultatif de jours de télétravail.
    var jttQuota: Double?
    /// Quota annuel facultatif de jours à Limoges.
    var limogesQuota: Double?
    var sites: [MonitoredSite] = []
    var checkMinutes: Int = SitePolicy.defaultCheckMinutes

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rtt = c.value(.rtt, default: LeaveAllowance())
        cp = c.value(.cp, default: LeaveAllowance())
        jttQuota = c.value(.jttQuota, default: nil)
        limogesQuota = c.value(.limogesQuota, default: nil)
        sites = c.value(.sites, default: [LossyElement<MonitoredSite>]()).compactMap(\.value)
        checkMinutes = c.value(.checkMinutes, default: SitePolicy.defaultCheckMinutes)
    }

    /// Droits d'un congé ; nil pour JTT et Limoges.
    func allowance(_ kind: DayStatusKind) -> LeaveAllowance? {
        switch kind {
        case .rtt: rtt
        case .cp: cp
        case .jtt, .limoges: nil
        }
    }

    func quota(_ kind: DayStatusKind) -> Double? {
        switch kind {
        case .jtt: jttQuota
        case .limoges: limogesQuota
        case .rtt, .cp: nil
        }
    }
}

/// Élément d'un tableau décodé seul : illisible, il est ignoré sans perdre le reste du tableau.
struct LossyElement<Value: Decodable>: Decodable {
    var value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}
