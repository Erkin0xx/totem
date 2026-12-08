import Foundation

/// Colonne de l'accueil : la large à gauche (sous l'heure), l'étroite à droite (sous les boutons).
enum HomeColumn: Sendable {
    case main, side
}

/// Emplacements de cartes de l'accueil.
///
/// Ajouter une carte : un cas ici, sa colonne, son rang par moment dans `rank(in:)`, puis sa vue
/// dans `HomePage.card(_:)`. Les cartes existantes ne changent pas. Une carte sans objet à l'instant
/// (pas de poubelle à sortir, pas de destination Waze) se masque elle-même et ne prend pas de place.
enum HomeCardSlot: String, CaseIterable, Sendable, Identifiable {
    case messages, lights, agenda
    case today, music, sunsetSky, bins, birthdays, energy, waze, trips, sport, health, importantDates, outings

    var id: String { rawValue }

    var column: HomeColumn {
        switch self {
        case .messages, .lights, .agenda: .main
        case .today, .music, .sunsetSky, .bins, .birthdays, .energy, .waze, .trips, .sport, .health, .importantDates, .outings: .side
        }
    }

    /// Prend la hauteur restante de sa colonne au lieu de sa hauteur idéale.
    var isFlexible: Bool { self == .agenda }

    /// Rang dans sa colonne, du haut vers le bas ; nil : masquée à ce moment.
    func rank(in moment: HomeMoment) -> Int? {
        if moment.isAbsent { return absentRank }
        let off = moment.isDayOff
        let leaves = moment.day.leavesHome
        switch (self, moment.period) {
        case (.messages, _): return 0

        case (.lights, .morning): return off ? 1 : 2
        case (.lights, _): return 1

        case (.agenda, .morning): return off ? 2 : 1
        case (.agenda, _): return 2

        // Le matin d'un départ, Waze passe avant le Soleil.
        case (.today, .morning): return leaves ? 1 : 0
        case (.today, _): return nil

        case (.music, .morning): return off ? 1 : 3
        case (.music, .night): return nil
        case (.music, _): return 0

        case (.sunsetSky, .evening): return 1
        case (.sunsetSky, .day): return 7
        case (.sunsetSky, _): return nil

        case (.bins, .morning): return off ? 3 : 2
        case (.bins, .night): return 0
        case (.bins, _): return off ? 3 : 1

        case (.birthdays, .night): return nil
        case (.birthdays, _): return off ? 1 : 3

        case (.energy, .night): return nil
        case (.energy, _): return 4

        // Prochains métros : utiles avant de partir, sans objet le soir et la nuit.
        case (.trips, .morning): return leaves ? 1 : nil
        case (.trips, .day): return off ? nil : 5
        case (.trips, _): return nil

        // Match ou séance du jour : la carte se masque d'elle-même sans événement aujourd'hui.
        case (.sport, .morning): return 4
        case (.sport, .night): return nil
        case (.sport, _): return 2

        // Pas et calories : un bilan du soir, ou le matin d'un jour de congé ; jamais pendant la journée de travail.
        case (.health, .evening): return 5
        case (.health, .morning): return off ? 5 : nil
        case (.health, _): return nil

        // Date importante dans la semaine : à côté des anniversaires, masquée la nuit.
        case (.importantDates, .night): return nil
        case (.importantDates, _): return off ? 2 : 3

        // Sorties du week-end : la carte ne s'affiche d'elle-même que le vendredi et le samedi.
        case (.outings, .day), (.outings, .evening): return 3
        case (.outings, _): return nil

        case (.waze, .morning): return leaves ? 0 : nil
        case (.waze, .day): return off ? 6 : 5
        case (.waze, _): return nil
        }
    }

    /// Maison vide (écran rallumé d'un toucher) : messages, lampes restées allumées, consommation.
    private var absentRank: Int? {
        switch self {
        case .messages: 0
        case .lights: 1
        case .energy: 0
        default: nil
        }
    }
}

struct HomeLayoutPlan: Hashable, Sendable {
    var main: [HomeCardSlot]
    var side: [HomeCardSlot]

    /// Accueil de la V1, à l'identique, quand l'adaptation est coupée : sans les cartes des ambiances.
    static let firstVersion = HomeLayoutPlan(main: [.messages, .lights, .agenda],
                                             side: [.music, .bins, .birthdays, .energy, .waze])
}

enum HomeLayoutRules {
    /// Cartes visibles par colonne, dans l'ordre. À rang égal, l'ordre de déclaration départage.
    static func plan(for moment: HomeMoment, slots: [HomeCardSlot] = HomeCardSlot.allCases) -> HomeLayoutPlan {
        func column(_ column: HomeColumn) -> [HomeCardSlot] {
            slots.enumerated()
                .compactMap { index, slot -> (Int, Int, HomeCardSlot)? in
                    guard slot.column == column, let rank = slot.rank(in: moment) else { return nil }
                    return (rank, index, slot)
                }
                .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
                .map(\.2)
        }
        return HomeLayoutPlan(main: column(.main), side: column(.side))
    }

    /// Moment que montre l'accueil : l'aperçu choisi dans les Réglages, le moment calculé, ou nil pour
    /// l'accueil fixe de la V1 quand l'adaptation est coupée.
    static func displayedMoment(computed: HomeMoment, adaptive: Bool, preview: DayPeriod?) -> HomeMoment? {
        if let preview {
            return HomeMoment(period: preview, day: computed.day, isAbsent: false)
        }
        return adaptive ? computed : nil
    }

    static func plan(for moment: HomeMoment?) -> HomeLayoutPlan {
        moment.map { plan(for: $0) } ?? .firstVersion
    }
}
