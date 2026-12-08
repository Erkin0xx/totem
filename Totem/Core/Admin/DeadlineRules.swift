import Foundation

/// Occurrence d'une échéance administrative.
struct DeadlineDue: Identifiable, Equatable, Sendable {
    var deadline: AdminDeadline
    /// Minuit à Paris.
    var date: Date
    /// Jours civils restants ; négatif si l'échéance ponctuelle est passée.
    var daysLeft: Int

    var id: String { "\(deadline.id.uuidString)|\(date.timeIntervalSince1970)" }

    /// Dans la fenêtre du rappel : la carte la met en avant.
    var isWithinReminder: Bool {
        daysLeft >= 0 && daysLeft <= max(1, deadline.reminderDaysBefore)
    }
}

enum DeadlineReminderKind: String, Codable, Sendable {
    /// Jour du rappel choisi (N jours avant).
    case reminder
    /// Veille de l'échéance.
    case eve
}

/// Notification d'échéance à envoyer maintenant.
struct PendingDeadlineReminder: Equatable, Sendable {
    var due: DeadlineDue
    var kind: DeadlineReminderKind
    /// Clés à marquer envoyées : celle du rappel et, en rattrapage, celle qu'il remplace.
    var keys: [String]
}

/// Mémoire des notifications d'échéance envoyées, persistée (`admin-reminders`) : une seule fois chacune,
/// même après un redémarrage.
struct DeadlineReminderLedger: Codable, Equatable, Sendable {
    /// Clé (échéance, jour, type) et instant d'envoi.
    var sent: [String: Date] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sent = c.value(.sent, default: [:])
    }
}

enum DeadlineRules {
    /// Les notifications partent à partir de cette heure, jamais la nuit.
    static let sendFrom = WallClock(hour: 9, minute: 0)
    /// Une clé plus vieille est oubliée : une échéance annuelle revient avec une autre date, donc une autre clé.
    static let ledgerRetention: TimeInterval = 400 * 86_400

    /// Occurrence le jour donné ou après. Annuelle : la date d'origine avancée d'années entières (un 29 février
    /// tombe le 28 les années communes). Ponctuelle et passée : nil.
    static func nextOccurrence(_ deadline: AdminDeadline, onOrAfter day: Date, time: TimeContext) -> Date? {
        let first = time.startOfDay(day)
        let anchor = time.startOfDay(deadline.date)
        guard anchor < first else { return anchor }
        guard deadline.recursYearly else { return nil }
        let elapsed = time.calendar.dateComponents([.year], from: anchor, to: first).year ?? 0
        for years in max(1, elapsed)...(elapsed + 2) {
            guard let shifted = time.calendar.date(byAdding: .year, value: years, to: anchor) else { continue }
            let date = time.startOfDay(shifted)
            if date >= first { return date }
        }
        return nil
    }

    /// Prochaines échéances, la plus proche d'abord.
    static func upcoming(_ deadlines: [AdminDeadline], now: Date, time: TimeContext) -> [DeadlineDue] {
        let today = time.startOfDay(now)
        return deadlines
            .compactMap { deadline in
                nextOccurrence(deadline, onOrAfter: today, time: time).map {
                    DeadlineDue(deadline: deadline, date: $0, daysLeft: time.daysBetween(today, $0))
                }
            }
            .sorted { ($0.date, $0.deadline.title) < ($1.date, $1.deadline.title) }
    }

    static func ledgerKey(_ deadline: AdminDeadline, date: Date, kind: DeadlineReminderKind, time: TimeContext) -> String {
        let parts = time.calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "\(deadline.id.uuidString)|\(day)|\(kind.rawValue)"
    }

    /// Notifications à envoyer maintenant. Le rappel part le jour choisi, ou dès que possible s'il a été manqué
    /// (iPad éteint, échéance saisie tard), tant que l'échéance n'est pas atteinte ; la veille part la veille.
    /// Si les deux sont dus ensemble, seule la veille part et le rappel est marqué fait.
    static func dueReminders(_ deadlines: [AdminDeadline], now: Date, ledger: DeadlineReminderLedger,
                             time: TimeContext) -> [PendingDeadlineReminder] {
        let today = time.startOfDay(now)
        guard now >= time.date(on: today, at: sendFrom) else { return [] }
        return upcoming(deadlines, now: now, time: time).compactMap { due in
            // Le jour même, il est trop tard pour prévenir.
            guard due.daysLeft >= 1 else { return nil }
            let eveKey = ledgerKey(due.deadline, date: due.date, kind: .eve, time: time)
            let reminderKey = ledgerKey(due.deadline, date: due.date, kind: .reminder, time: time)
            let hasReminder = due.deadline.reminderDaysBefore >= 2
            let reminderPending = hasReminder && due.daysLeft <= due.deadline.reminderDaysBefore
                && ledger.sent[reminderKey] == nil
            if due.daysLeft == 1, ledger.sent[eveKey] == nil {
                return PendingDeadlineReminder(due: due, kind: .eve, keys: reminderPending ? [eveKey, reminderKey] : [eveKey])
            }
            if reminderPending {
                return PendingDeadlineReminder(due: due, kind: .reminder, keys: [reminderKey])
            }
            return nil
        }
    }

    static func markSent(_ reminder: PendingDeadlineReminder, in ledger: inout DeadlineReminderLedger, now: Date) {
        for key in reminder.keys { ledger.sent[key] = now }
        ledger.sent = ledger.sent.filter { now.timeIntervalSince($0.value) < ledgerRetention }
    }

    static func message(_ reminder: PendingDeadlineReminder, format: FrenchFormat) -> PushMessage {
        let due = reminder.due
        let title = due.deadline.title.nonEmptyTrimmed ?? "Échéance"
        let day = format.longDate(due.date).lowercased()
        let body = switch reminder.kind {
        case .eve: "C'est demain, \(day)."
        case .reminder: due.daysLeft == 1 ? "C'est demain, \(day)." : "Dans \(due.daysLeft) jours, le \(day)."
        }
        return PushMessage(
            title: reminder.kind == .eve ? "Demain : \(title)" : "Échéance : \(title)",
            body: body,
            priority: reminder.kind == .eve ? .high : .normal,
            tags: ["date"],
            tag: "echeance-\(due.deadline.id.uuidString.prefix(8).lowercased())"
        )
    }
}
