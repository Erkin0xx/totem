import Foundation

struct CalendarEvent: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var start: Date
    /// Exclusive. Pour une journée entière : minuit du lendemain à Paris.
    var end: Date
    var isAllDay: Bool
    var location: String?
    var calendarId: String
    var calendarTitle: String?
    var colorHex: String?
    /// Calendrier partagé de sa copine, affiché dans une couleur à part.
    var isPartner: Bool = false
}

struct CalendarInfo: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var colorHex: String?
    var isWritable: Bool
}

enum CalendarAuthorization: Sendable, Equatable {
    case notDetermined, denied, restricted, writeOnly, fullAccess
}

/// Statut du jour, posé en événement « toute la journée » au titre exact.
enum DayStatusKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case rtt = "RTT"
    case cp = "CP"
    case jtt = "JTT"
    case limoges = "Limoges"

    var id: String { rawValue }
    var title: String { rawValue }
}

struct DayStatus: Identifiable, Hashable, Sendable {
    var id: String
    var kind: DayStatusKind
    /// Jours couverts, fin exclusive.
    var interval: DateInterval
    /// Vrai seulement pour les événements du calendrier « Totem » : seuls ceux-là se retirent.
    var isOwnedByTotem: Bool
}

struct Birthday: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    /// Prochaine occurrence, minuit à Paris.
    var date: Date
    var age: Int?
}

struct Holiday: Hashable, Sendable, Codable {
    /// Minuit du jour à Paris.
    var date: Date
    var name: String
}

struct BinRule: Identifiable, Hashable, Sendable, Codable {
    var id: UUID = UUID()
    var weekday: Weekday
    var label: String
    var colorHex: String
}

/// Événement tel que le magasin d'événements le rend (EventKit ou démo), avant normalisation.
/// Journée entière à la façon d'EventKit : fin le dernier jour à 23:59:59, ou égale au début.
struct StoredEvent: Hashable, Sendable {
    /// `eventIdentifier` d'EventKit, commun à toutes les occurrences d'une récurrence.
    var identifier: String
    var title: String?
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
    var calendarId: String
    var calendarTitle: String?
    var colorHex: String?
    var isCanceled: Bool = false
}

/// Anniversaire lu dans une fiche contact, année facultative.
struct ContactBirthday: Hashable, Sendable {
    var id: String
    var name: String
    var month: Int
    var day: Int
    var year: Int?
}

/// Rappel de bac : affiché la veille de la collecte à partir de l'heure réglée, jusqu'au jour même à midi.
struct BinReminder: Hashable, Sendable {
    /// Minuit du jour de collecte à Paris.
    var collectionDay: Date
    var rules: [BinRule]
    var isCollectionToday: Bool

    /// « Bac vert », « Bac vert et bac jaune ».
    var title: String {
        let labels = rules.map(\.label)
        guard labels.count > 1 else { return labels.first ?? "Poubelles" }
        let rest = labels.dropFirst().map { $0.prefix(1).lowercased() + $0.dropFirst() }
        return ([labels[0]] + rest.dropLast()).joined(separator: ", ") + " et " + (rest.last ?? "")
    }
}
