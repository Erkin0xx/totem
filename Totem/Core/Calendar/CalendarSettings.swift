import Foundation

struct CalendarSettings: Codable, Equatable, Sendable {
    /// Calendriers affichés sur l'accueil. Vide : tous.
    var visibleCalendarIds: [String] = []
    var partnerCalendarId: String?
    var partnerColorHex: String = "#FF9F0A"
    /// Agenda sur l'accueil : la journée ou la semaine (décision 029). Le gabarit repasse seul à la journée quand
    /// la semaine ne tient pas.
    var homeFormat: HomeAgendaFormat = .week

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visibleCalendarIds = c.value(.visibleCalendarIds, default: [])
        partnerCalendarId = c.value(.partnerCalendarId, default: nil)
        partnerColorHex = c.value(.partnerColorHex, default: "#FF9F0A")
        homeFormat = c.value(.homeFormat, default: .week)
    }
}

struct BinSettings: Codable, Equatable, Sendable {
    var rules: [BinRule] = BinSettings.defaultRules
    /// Heure à partir de laquelle le rappel s'affiche la veille.
    var reminderTime: WallClock = WallClock(hour: 18, minute: 0)
    /// Jours déjà marqués « fait » (minuit du jour de collecte).
    var doneCollectionDays: [Date] = []

    static let defaultRules = [
        BinRule(weekday: .tuesday, label: "Bac vert", colorHex: "#30D158"),
        BinRule(weekday: .thursday, label: "Bac jaune", colorHex: "#FFD60A"),
    ]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = c.value(.rules, default: BinSettings.defaultRules)
        reminderTime = c.value(.reminderTime, default: WallClock(hour: 18, minute: 0))
        doneCollectionDays = c.value(.doneCollectionDays, default: [])
    }
}
