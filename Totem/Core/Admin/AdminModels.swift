import Foundation
import os

extension Log {
    static let admin = Logger(subsystem: "fr.piegelin.totem", category: "admin")
}

/// Périodicité d'un abonnement. « Autre » : tous les N mois (trimestre, semestre...).
enum BillingPeriod: String, Codable, Sendable, CaseIterable, Identifiable {
    case monthly, yearly, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .monthly: "Mensuel"
        case .yearly: "Annuel"
        case .custom: "Autre"
        }
    }
}

enum SubscriptionCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case video, music, software, telecom, insurance, energy, sport, press, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .video: "Vidéo"
        case .music: "Musique"
        case .software: "Logiciels et cloud"
        case .telecom: "Téléphone et internet"
        case .insurance: "Assurance"
        case .energy: "Énergie"
        case .sport: "Sport"
        case .press: "Presse"
        case .other: "Autre"
        }
    }

    var systemImage: String {
        switch self {
        case .video: "play.tv"
        case .music: "music.note"
        case .software: "icloud"
        case .telecom: "antenna.radiowaves.left.and.right"
        case .insurance: "shield"
        case .energy: "bolt"
        case .sport: "figure.run"
        case .press: "newspaper"
        case .other: "creditcard"
        }
    }
}

struct Subscription: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name = ""
    /// Montant prélevé à chaque échéance, en euros.
    var amount: Double = 0
    var period = BillingPeriod.monthly
    /// Mois entre deux prélèvements pour la périodicité « Autre ».
    var intervalMonths = 3
    /// Une échéance connue (minuit à Paris) ; les suivantes s'en déduisent, même si elle est passée.
    var nextDue: Date
    var category = SubscriptionCategory.other
    /// Résilié : gardé pour mémoire, hors du total.
    var isActive = true

    init(id: UUID = UUID(), name: String, amount: Double, period: BillingPeriod, intervalMonths: Int = 3, nextDue: Date,
         category: SubscriptionCategory = .other, isActive: Bool = true) {
        self.id = id
        self.name = name
        self.amount = amount
        self.period = period
        self.intervalMonths = intervalMonths
        self.nextDue = nextDue
        self.category = category
        self.isActive = isActive
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nextDue = try c.decode(Date.self, forKey: .nextDue)
        id = c.value(.id, default: UUID())
        name = c.value(.name, default: "")
        amount = c.value(.amount, default: 0)
        period = c.value(.period, default: .monthly)
        intervalMonths = c.value(.intervalMonths, default: 3)
        category = c.value(.category, default: .other)
        isActive = c.value(.isActive, default: true)
    }

    /// Mois entre deux prélèvements.
    var months: Int {
        switch period {
        case .monthly: 1
        case .yearly: 12
        case .custom: max(1, intervalMonths)
        }
    }
}

/// Échéance administrative : assurance, contrôle technique, impôts, passeport...
struct AdminDeadline: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title = ""
    /// Jour de l'échéance, minuit à Paris. Annuelle : une occurrence connue, les suivantes s'en déduisent.
    var date: Date
    /// Jours avant l'échéance pour le premier rappel ; 0 ou 1 : seulement la veille.
    var reminderDaysBefore = 30
    var recursYearly = false

    init(id: UUID = UUID(), title: String, date: Date, reminderDaysBefore: Int = 30, recursYearly: Bool = false) {
        self.id = id
        self.title = title
        self.date = date
        self.reminderDaysBefore = reminderDaysBefore
        self.recursYearly = recursYearly
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(Date.self, forKey: .date)
        id = c.value(.id, default: UUID())
        title = c.value(.title, default: "")
        reminderDaysBefore = c.value(.reminderDaysBefore, default: 30)
        recursYearly = c.value(.recursYearly, default: false)
    }
}

/// Objectif d'épargne tenu à la main, sans lien bancaire.
struct SavingsGoal: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name = ""
    var target: Double = 0
    var current: Double = 0
    /// Sans date, pas d'effort mensuel calculé.
    var targetDate: Date?

    init(id: UUID = UUID(), name: String, target: Double, current: Double, targetDate: Date?) {
        self.id = id
        self.name = name
        self.target = target
        self.current = current
        self.targetDate = targetDate
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: UUID())
        name = c.value(.name, default: "")
        target = c.value(.target, default: 0)
        current = c.value(.current, default: 0)
        targetDate = c.value(.targetDate, default: nil)
    }
}

/// Données de la vie administrative, saisies sur l'iPad (fichier `admin-data`). Versionnées pour une
/// synchronisation éventuelle ; une entrée illisible est écartée sans perdre les autres.
struct AdminData: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var subscriptions: [Subscription] = []
    var deadlines: [AdminDeadline] = []
    var goals: [SavingsGoal] = []

    init(subscriptions: [Subscription] = [], deadlines: [AdminDeadline] = [], goals: [SavingsGoal] = []) {
        self.subscriptions = subscriptions
        self.deadlines = deadlines
        self.goals = goals
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.value(.version, default: Self.currentVersion)
        subscriptions = c.lossyArray(.subscriptions)
        deadlines = c.lossyArray(.deadlines)
        goals = c.lossyArray(.goals)
    }

    var isEmpty: Bool { subscriptions.isEmpty && deadlines.isEmpty && goals.isEmpty }
}

/// Réglages non secrets de la vie administrative.
struct AdminSettings: Codable, Equatable, Sendable {
    /// Zone du calendrier scolaire, libellé exact du jeu de données (`Zone C` pour Toulouse).
    var schoolZone = SchoolZone.defaultZone

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schoolZone = c.value(.schoolZone, default: SchoolZone.defaultZone)
    }
}

enum SchoolZone {
    static let defaultZone = "Zone C"
    /// Valeurs du champ `zones` du jeu « fr-en-calendrier-scolaire ».
    static let all = [
        "Zone A", "Zone B", "Zone C", "Corse", "Guadeloupe", "Guyane", "Martinique", "Mayotte",
        "Nouvelle Calédonie", "Polynésie", "Réunion", "Saint Pierre et Miquelon", "Wallis et Futuna",
    ]
}

private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

extension KeyedDecodingContainer {
    /// Tableau lu élément par élément : un élément illisible est ignoré, pas tout le tableau.
    func lossyArray<Element: Decodable>(_ key: Key) -> [Element] {
        let items = (try? decodeIfPresent([Lossy<Element>].self, forKey: key)) ?? nil
        return items?.compactMap(\.value) ?? []
    }
}
