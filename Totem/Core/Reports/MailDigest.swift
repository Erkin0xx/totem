import Foundation

enum MailDigestStatus: String, Codable, Sendable, CaseIterable {
    case todo, done, ignored
}

/// Mail important résumé par Claude (table `public.mail_digests`, migration 0005).
struct MailDigest: Identifiable, Hashable, Sendable {
    var id: UUID
    var sender: String
    var subject: String
    var summary: String
    /// Ce qu'il faut faire : « Payer la facture », « Répondre avant vendredi ».
    var action: String?
    /// Minuit à Paris du jour d'échéance.
    var dueOn: Date?
    var status: MailDigestStatus
    var receivedAt: Date?
    var createdAt: Date
}

/// Ligne de `mail_digests`, lue avec tolérance : Claude l'écrit à la main, Totem ne doit perdre une ligne
/// que si elle n'a rien à montrer.
struct MailDigestRow: Decodable, Sendable {
    var id: UUID
    var sender: String
    var subject: String
    var summary: String
    var action: String?
    var dueOn: String?
    var status: MailDigestStatus
    var receivedAt: Date?
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, sender, subject, summary, action, status
        case dueOn = "due_on"
        case receivedAt = "received_at"
        case createdAt = "created_at"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        func text(_ key: CodingKeys) -> String {
            (c.value(key, default: String?.none) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        sender = text(.sender)
        subject = text(.subject)
        summary = text(.summary)
        action = text(.action).nonEmptyTrimmed
        guard !subject.isEmpty || !summary.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .subject, in: c, debugDescription: "Ni objet ni résumé")
        }
        let rawStatus = text(.status).lowercased()
        if rawStatus.isEmpty {
            status = .todo
        } else if let known = MailDigestStatus(rawValue: rawStatus) {
            status = known
        } else {
            throw DecodingError.dataCorruptedError(forKey: .status, in: c, debugDescription: "Statut inconnu")
        }
        dueOn = text(.dueOn).nonEmptyTrimmed
        receivedAt = c.value(.receivedAt, default: String?.none).flatMap { SupabaseDate.parse($0) }
        createdAt = c.value(.createdAt, default: String?.none).flatMap { SupabaseDate.parse($0) }
    }

    func model(time: TimeContext) -> MailDigest {
        MailDigest(id: id, sender: sender, subject: subject, summary: summary, action: action,
                   dueOn: dueOn.flatMap { MailDigestRules.day($0, time: time) }, status: status,
                   receivedAt: receivedAt, createdAt: createdAt ?? receivedAt ?? .distantPast)
    }
}

/// Changement de statut écrit par Totem.
struct MailDigestPatch: Encodable, Sendable {
    var status: MailDigestStatus
}

enum MailDigestRules {
    static let maxShown = 3

    /// « 2026-12-15 » ou un horodatage complet : le jour civil à Paris.
    static func day(_ text: String, time: TimeContext) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        if text.count == 10, parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]),
           let date = time.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
           time.calendar.component(.day, from: date) == parts[2] {
            return date
        }
        return SupabaseDate.parse(text).map { time.startOfDay($0) }
    }

    /// Mails à traiter : échéance la plus proche d'abord, puis les plus récents.
    static func pending(_ digests: [MailDigest]) -> [MailDigest] {
        digests.filter { $0.status == .todo }.sorted { a, b in
            switch (a.dueOn, b.dueOn) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.createdAt > b.createdAt
            }
        }
    }

    /// « Impots.gouv <no-reply@dgfip.finances.gouv.fr> » donne « Impots.gouv » ; une adresse seule reste telle quelle.
    static func senderName(_ sender: String) -> String {
        var name = sender
        if let open = name.firstIndex(of: "<") {
            let before = name[..<open].trimmingCharacters(in: .whitespaces)
            if !before.isEmpty { name = before } else {
                name = name[name.index(after: open)...].replacingOccurrences(of: ">", with: "")
            }
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ").union(.whitespaces))
        return name.isEmpty ? "Expéditeur inconnu" : name
    }

    /// « En retard », « Aujourd'hui », « Demain », « Dans 4 jours », « Le 28 décembre ».
    static func dueLabel(_ due: Date, now: Date, time: TimeContext) -> String {
        let days = time.daysBetween(now, due)
        switch days {
        case ..<0: return "En retard"
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        case 2...6: return "Dans \(days) jours"
        default: return "Le \(FrenchFormat(time: time).dayMonth(due))"
        }
    }

    static func isUrgent(_ due: Date?, now: Date, time: TimeContext) -> Bool {
        guard let due else { return false }
        return time.daysBetween(now, due) <= 1
    }
}
