import CoreGraphics
import Foundation
import Testing
@testable import Totem

struct HomeMomentTests {
    let paris = TimeContext.paris

    /// Mardi 8 décembre 2026, coucher à 17:21 : la soirée commence à 16:36.
    func winter(_ clock: String, today: DayVerdict? = .office, tomorrow: DayVerdict? = .office,
                presence: PresenceState = .present, goodNight: Bool = false) -> HomeMoment {
        HomeMomentRules.moment(at: iso("2026-12-08T\(clock):00+01:00"), sunset: iso("2026-12-08T17:21:00+01:00"),
                               today: today, tomorrow: tomorrow, presence: presence, isGoodNight: goodNight, time: paris)
    }

    @Test func winterOfficeDayBoundaries() {
        #expect(winter("04:59").period == .night)
        #expect(winter("05:00").period == .morning)
        #expect(winter("09:59").period == .morning)
        #expect(winter("10:00").period == .day)
        #expect(winter("16:35").period == .day)
        #expect(winter("16:36").period == .evening)
        #expect(winter("22:59").period == .evening)
        #expect(winter("23:00").period == .night)
        #expect(!winter("12:00").isDayOff)
    }

    @Test func summerEveningWaitsForSevenPm() {
        // Mercredi 17 juin 2026, coucher vers 21:50 : la soirée est bornée à 19:00.
        let sunset = iso("2026-06-17T21:50:00+02:00")
        func period(_ clock: String) -> DayPeriod {
            HomeMomentRules.moment(at: iso("2026-06-17T\(clock):00+02:00"), sunset: sunset, today: .office, tomorrow: .office,
                                   presence: .present, isGoodNight: false, time: paris).period
        }
        #expect(period("18:59") == .day)
        #expect(period("19:00") == .evening)
        #expect(period("22:30") == .evening)
        #expect(period("23:00") == .night)
    }

    @Test func earlySunsetIsClampedToFourPm() {
        let day = iso("2026-12-21T12:00:00+01:00")
        #expect(HomeMomentRules.eveningStart(on: day, sunset: iso("2026-12-21T16:30:00+01:00"), time: paris) == 16 * 60)
        #expect(HomeMomentRules.eveningStart(on: day, sunset: nil, time: paris) == 18 * 60)
        // Un coucher d'un autre jour (cache périmé) ne compte pas.
        #expect(HomeMomentRules.eveningStart(on: day, sunset: iso("2026-12-19T17:00:00+01:00"), time: paris) == 18 * 60)
    }

    @Test func weekendMorningLastsLongerAndFridayNightStartsAtMidnight() {
        let sunset = iso("2026-12-12T17:22:00+01:00")
        func moment(_ date: String, today: DayVerdict?, tomorrow: DayVerdict?) -> HomeMoment {
            HomeMomentRules.moment(at: iso(date), sunset: sunset, today: today, tomorrow: tomorrow, presence: .present,
                                   isGoodNight: false, time: paris)
        }
        let saturday = moment("2026-12-12T11:00:00+01:00", today: .weekend, tomorrow: .weekend)
        #expect(saturday.period == .morning)
        #expect(saturday.isDayOff)
        #expect(moment("2026-12-12T11:30:00+01:00", today: .weekend, tomorrow: .weekend).period == .day)
        #expect(moment("2026-12-11T23:30:00+01:00", today: .office, tomorrow: .weekend).period == .evening)
        #expect(moment("2026-12-12T00:10:00+01:00", today: .weekend, tomorrow: .weekend).period == .night)
        // Dimanche soir, bureau le lendemain : nuit à 23:00.
        #expect(moment("2026-12-13T23:00:00+01:00", today: .weekend, tomorrow: .office).period == .night)
    }

    @Test func dayOffComesFromTheAutomationsVerdict() {
        #expect(winter("10:30", today: .status(.rtt)).isDayOff)
        #expect(winter("10:30", today: .status(.rtt)).period == .morning)
        #expect(winter("10:30", today: .holiday).isDayOff)
        // Agenda illisible ou verdict pas encore calculé : le jour de la semaine décide.
        #expect(winter("10:30", today: .status(.cp)).day == .rest)
        #expect(!winter("10:30", today: .calendarUnavailable).isDayOff)
        #expect(!winter("10:30", today: nil).isDayOff)
        let saturday = HomeMomentRules.moment(at: iso("2026-12-12T10:30:00+01:00"), sunset: nil, today: nil, tomorrow: nil,
                                              presence: .present, isGoodNight: false, time: paris)
        #expect(saturday.isDayOff)
    }

    @Test func remoteWorkAndLimogesAreWorkdaysAwayFromTheOffice() {
        let remote = winter("09:30", today: .status(.jtt))
        #expect(remote.day == .remote)
        #expect(!remote.isDayOff)
        #expect(remote.period == .morning)
        #expect(winter("10:00", today: .status(.jtt)).period == .day)
        #expect(!remote.label.contains("repos"))
        #expect(winter("09:30", today: .status(.limoges)).day == .away)
        // Télétravail le lendemain : la nuit commence à 23:00 comme avant un jour au bureau.
        #expect(winter("23:00", tomorrow: .status(.jtt)).period == .night)
        #expect(winter("23:00", tomorrow: .status(.rtt)).period == .evening)
    }

    @Test func absenceAndGoodNight() {
        #expect(winter("18:00", presence: .absent).isAbsent)
        #expect(!winter("18:00", presence: .unknown).isAbsent)
        #expect(winter("20:00", goodNight: true).period == .night)
    }
}

struct HomeLayoutRulesTests {
    func plan(_ period: DayPeriod, off: Bool = false, absent: Bool = false, day: DayKind? = nil) -> HomeLayoutPlan {
        HomeLayoutRules.plan(for: HomeMoment(period: period, day: day ?? (off ? .rest : .office), isAbsent: absent))
    }

    @Test func adaptationOffIsTheFirstVersionWithoutTheCardsThatLeftHome() {
        let fixed = HomeLayoutRules.plan(for: nil as HomeMoment?)
        #expect(fixed.main == [.messages, .lights, .agenda])
        #expect(fixed.side == [.music, .birthdays, .energy, .waze])
    }

    @Test func homeKeepsOnlyTheAgreedCards() {
        // Accueil v3 : trajets, poubelles, sport, santé, sorties et coucher du soleil restent sur leurs pages.
        #expect(Set(HomeCardSlot.allCases) == [.messages, .lights, .agenda, .today, .music, .birthdays, .energy,
                                               .waze, .importantDates])
    }

    @Test func daytimeOrder() {
        #expect(plan(.day).main == [.messages, .lights, .agenda])
        #expect(plan(.day).side == [.music, .birthdays, .importantDates, .energy, .waze])
        #expect(plan(.day, off: true).side == [.music, .birthdays, .importantDates, .energy, .waze])
    }

    @Test func wazeStaysOnTheMorningOfADayAwayButNotWhenWorkingFromHome() {
        #expect(plan(.morning, day: .away).side.contains(.waze))
        #expect(!plan(.morning, day: .remote).side.contains(.waze))
        #expect(plan(.morning, day: .remote).main == plan(.morning).main)
    }

    @Test func morningPutsTheAgendaAndTheDepartureFirst() {
        let office = plan(.morning)
        #expect(office.main == [.messages, .agenda, .lights])
        #expect(office.side == [.waze, .today, .music, .birthdays, .importantDates, .energy])
        let dayOff = plan(.morning, off: true)
        #expect(dayOff.main == [.messages, .lights, .agenda])
        #expect(dayOff.side == [.today, .music, .birthdays, .importantDates, .energy])
    }

    @Test func eveningShowsLightsAndMusic() {
        let evening = plan(.evening)
        #expect(evening.main == [.messages, .lights, .agenda])
        #expect(evening.side == [.music, .birthdays, .importantDates, .energy])
    }

    @Test func nightIsBare() {
        let night = plan(.night)
        #expect(night.main == [.messages, .lights, .agenda])
        #expect(night.side.isEmpty)
    }

    @Test func absenceKeepsMessagesLightsAndEnergy() {
        for period in DayPeriod.allCases {
            let absent = plan(period, absent: true)
            #expect(absent.main == [.messages, .lights])
            #expect(absent.side == [.energy])
        }
    }

    @Test func everySlotStaysInItsColumn() {
        for period in DayPeriod.allCases {
            for off in [false, true] {
                let result = plan(period, off: off)
                #expect(result.main.allSatisfy { $0.column == .main })
                #expect(result.side.allSatisfy { $0.column == .side })
                #expect(Set(result.main + result.side).count == result.main.count + result.side.count)
            }
        }
    }

    @Test func adaptationCanBeTurnedOffOrPreviewed() {
        let computed = HomeMoment(period: .evening, day: .rest, isAbsent: true)
        #expect(HomeLayoutRules.displayedMoment(computed: computed, adaptive: false, preview: nil) == nil)
        #expect(HomeLayoutRules.displayedMoment(computed: computed, adaptive: true, preview: nil) == computed)
        #expect(HomeLayoutRules.displayedMoment(computed: computed, adaptive: false, preview: .morning)
                == HomeMoment(period: .morning, day: .rest, isAbsent: false))
    }
}

struct HomeGridFitTests {
    typealias Slot = HomeGridFit.Slot

    @Test func cardsFlowInOrderAndStretchToFillTheirColumn() {
        // Trois colonnes de 290 : deux demi-cartes dans la première, une carte pleine dans la deuxième.
        let ideals: [[CGFloat?]] = [[100, 100, 100], [120, 120, 120], [250, 250, 250]]
        let columns = HomeGridFit.columns(ideals: ideals, columnCount: 3, height: 290, spacing: 16)
        #expect(columns[0] == [Slot(item: 0, y: 0, height: 127), Slot(item: 1, y: 143, height: 147)])
        #expect(columns[1] == [Slot(item: 2, y: 0, height: 290)])
        #expect(columns[2].isEmpty)
    }

    @Test func emptyCardsTakeNoPlace() {
        let ideals: [[CGFloat?]] = [[0, 0, 0], [100, 100, 100], [0, 0, 0]]
        let columns = HomeGridFit.columns(ideals: ideals, columnCount: 3, height: 290, spacing: 16)
        #expect(columns[0] == [Slot(item: 1, y: 0, height: 290)])
        #expect(columns[1].isEmpty && columns[2].isEmpty)
    }

    @Test func aCardTooTallForAnEmptyColumnIsFoldedAndTheNextOneTakesThePlace() {
        let ideals: [[CGFloat?]] = [[400, 400, 400], [80, 80, 80]]
        let columns = HomeGridFit.columns(ideals: ideals, columnCount: 3, height: 290, spacing: 16)
        #expect(columns[0] == [Slot(item: 1, y: 0, height: 290)])
    }

    @Test func whatNoLongerFitsIsFoldedNeverCut() {
        let ideals = [[CGFloat?]](repeating: [200, 200, 200], count: 5)
        let columns = HomeGridFit.columns(ideals: ideals, columnCount: 3, height: 290, spacing: 16)
        #expect(columns.map { $0.map(\.item) } == [[0], [1], [2]])
        for column in columns {
            #expect(column.reduce(0) { $0 + $1.height } + CGFloat(max(0, column.count - 1)) * 16 <= 290.5)
        }
    }

    @Test func theIdealIsReadAtTheWidthOfTheTargetColumn() {
        // Plus étroite dans la colonne 1, la carte y est trop haute et part dans la colonne 2.
        let ideals: [[CGFloat?]] = [[150, 150, 150], [200, 120, 120]]
        let columns = HomeGridFit.columns(ideals: ideals, columnCount: 3, height: 290, spacing: 16)
        #expect(columns[0].map(\.item) == [0])
        #expect(columns[1] == [Slot(item: 1, y: 0, height: 290)])
    }

    @Test func theFlexibleCardTakesTheRestOfItsColumn() {
        let ideals: [[CGFloat?]] = [[52], [nil]]
        let column = HomeGridFit.columns(ideals: ideals, columnCount: 1, height: 290, spacing: 16)[0]
        #expect(column == [Slot(item: 0, y: 0, height: 52), Slot(item: 1, y: 68, height: 222)])
        let folded = HomeGridFit.columns(ideals: [[200], [nil]], columnCount: 1, height: 290, spacing: 16)[0]
        #expect(folded.map(\.item) == [0])
    }

    @Test func aCardGoesToTheFirstColumnWhereItFitsInsteadOfClosingTheColumn() {
        // Matin : le Soleil (130) laisse 144 pt ; la musique (250) passe à côté, les anniversaires (140) remontent.
        let ideals: [[CGFloat?]] = [[130, 130, 130], [250, 250, 250], [140, 140, 140]]
        let fit = HomeGridFit.fit(ideals: ideals, heights: [290, 290, 290], spacing: 16)
        #expect(fit.columns[0].map(\.item) == [0, 2])
        #expect(fit.columns[1].map(\.item) == [1])
        #expect(fit.folded.isEmpty)
    }

    @Test func aHalfCardIsNotStretchedWhileAnotherCanTakeThePlace() {
        let ideals: [[CGFloat?]] = [[130, 130, 130], [300, 300, 300], [100, 100, 100]]
        let fit = HomeGridFit.fit(ideals: ideals, heights: [290, 290, 290], spacing: 16)
        #expect(fit.columns[0].map(\.item) == [0, 2])
        #expect(fit.folded == [1])
    }

    @Test func cardsDatedTodayArePlacedFirstAndKeepTheirOrderInTheColumn() {
        // Trois cartes de 200 pour deux colonnes : sans priorité, la troisième est repliée ; datée du jour, elle passe.
        let ideals = [[CGFloat?]](repeating: [200, 200], count: 3)
        let plain = HomeGridFit.fit(ideals: ideals, heights: [290, 290], spacing: 16)
        #expect(plain.folded == [2])
        let dated = HomeGridFit.fit(ideals: ideals, priority: [false, false, true], heights: [290, 290], spacing: 16)
        #expect(dated.columns.map { $0.map(\.item) } == [[2], [0]])
        #expect(dated.folded == [1])

        let small: [[CGFloat?]] = [[100], [100], [60]]
        let ordered = HomeGridFit.fit(ideals: small, priority: [false, false, true], heights: [300], spacing: 16)
        #expect(ordered.columns[0].map(\.item) == [0, 1, 2])
    }

    @Test func foldedCardsAreListedButEmptyOnesAreNot() {
        let ideals: [[CGFloat?]] = [[0, 0], [400, 400], [100, 100]]
        let fit = HomeGridFit.fit(ideals: ideals, heights: [290, 0], spacing: 16)
        #expect(fit.folded == [1])
        #expect(fit.columns[0].map(\.item) == [2])
        #expect(fit.columns[1].isEmpty)
    }

    @Test func anUnusedColumnGivesItsWidthToTheOthers() {
        #expect(HomeGridFit.widths(total: 968, fractions: [1.35, 1], used: [true, true], spacing: 16)
                .map { ($0 * 10).rounded() / 10 } == [546.9, 405.1])
        #expect(HomeGridFit.widths(total: 968, fractions: [1.35, 1], used: [true, false], spacing: 16) == [968, 0])
        #expect(HomeGridFit.widths(total: 968, fractions: [1, 1, 1], used: [true, false, true], spacing: 16) == [476, 0, 476])
        #expect(HomeGridFit.widths(total: 968, fractions: [1, 1, 1], used: [false, false, false], spacing: 16) == [0, 0, 0])
    }

    @Test func cardsAreRemeasuredAtTheWidthTheyAreActuallyGiven() {
        // La nuit : seule la colonne principale de la rangée 2 est occupée et prend toute la largeur. Mesurées à
        // 284, les cartes y étaient posées à 884 : la seconde mesure se fait à 884 (géométrie de la barre verticale,
        // la règle ne dépend pas de la largeur).
        let measured: [CGFloat] = [368, 284, 284, 284]
        let actual: [CGFloat] = [0, 884, 0, 0]
        #expect(!HomeGridFit.isMeasuredAtActualWidths(measured: measured, actual: actual))
        let remeasured = HomeGridFit.remeasureWidths(measured: measured, actual: actual)
        #expect(remeasured == [368, 884, 284, 284])
        #expect(HomeGridFit.isMeasuredAtActualWidths(measured: remeasured, actual: actual))
    }

    @Test func emptyColumnsDoNotCountWhenComparingWidths() {
        #expect(HomeGridFit.isMeasuredAtActualWidths(measured: [368, 284, 284, 284], actual: [368, 284, 284, 284]))
        #expect(HomeGridFit.isMeasuredAtActualWidths(measured: [368, 284, 284, 284], actual: [368, 0, 0, 0]))
        #expect(!HomeGridFit.isMeasuredAtActualWidths(measured: [368, 284, 284, 284], actual: [368, 434, 434, 0]))
    }

    // MARK: Gabarit complet

    typealias Item = HomeGridFit.Item
    static let size = HomeGridFit.referenceSize
    /// Zone des rangées sous l'en-tête de 128 : 728 - 128 - 16.
    static let rows: CGFloat = 584

    private func layout(_ items: [Item], preferred: HomeAgendaFormat = .week,
                        ideal: (Int, CGFloat) -> CGFloat?) -> HomeGridFit.Layout {
        HomeGridFit.layout(items: items, width: Self.size.width, height: Self.rows, spacing: 16, preferred: preferred,
                           ideal: ideal)
    }

    /// Soirée d'Erki : lampes (2 pièces), messages, agenda du jour, bande de la semaine, musique, anniversaires.
    private let evening: [Item] = [
        Item(role: .wide), Item(role: .main), Item(role: .week), Item(role: .main, isFlexible: true),
        Item(role: .flow), Item(role: .flow),
    ]

    private func eveningIdeal(_ item: Int, _ width: CGFloat) -> CGFloat? {
        switch item {
        case 0: 232
        case 1: 91
        case 2: 300
        case 3: nil
        case 4: 150
        case 5: 110
        default: 0
        }
    }

    @Test func theFirstRowTakesTheHeightOfItsContentAndTheWeekGetsTheRest() {
        let result = layout(evening, ideal: eveningIdeal)
        #expect(result.format == .week)
        // Rangée 1 : lampes à 232 ; messages puis musique dans la première colonne (91 + 16 + 150 = 257).
        #expect(result.firstRowHeight == 257)
        #expect(result.secondRowHeight == Self.rows - 257 - 16)
        #expect(result.frames[2] == CGRect(x: 0, y: 273, width: Self.size.width, height: Self.rows - 273))
        #expect(result.frames[0]?.height == 257)
        #expect(result.unused == [3])
        #expect(result.frames[3] == nil)
        // Les messages passent avant les autres cartes, dans la rangée 1 ; les anniversaires, seuls dans la
        // dernière colonne, ne sont pas repliés.
        #expect(result.frames[1]?.minY == 0)
        #expect(result.frames[5]?.height == 257)
        #expect(result.folded.isEmpty)
    }

    @Test func theDayFormatKeepsTheMainColumnAndHidesTheWeek() {
        let result = layout(evening, preferred: .day, ideal: eveningIdeal)
        #expect(result.format == .day)
        #expect(result.unused == [2])
        // Rangée 1 : lampes (232) à côté de la musique et des anniversaires empilés (150 + 16 + 110) ; messages et
        // agenda dans la rangée 2, qui prend toute la largeur.
        #expect(result.firstRowHeight == 276)
        #expect(result.frames[1] == CGRect(x: 0, y: 292, width: Self.size.width, height: 91))
        #expect(result.frames[3]?.height == Self.rows - 292 - 91 - 16)
        #expect(result.folded.isEmpty)
    }

    @Test func theWeekFallsBackToTheDayWhenItWouldBeTooShort() {
        // Écran plus bas (500 pt de rangées) : la bande n'aurait plus deux rendez-vous par jour, format Journée.
        let result = HomeGridFit.layout(items: evening, width: Self.size.width, height: 500, spacing: 16,
                                        preferred: .week, ideal: eveningIdeal)
        #expect(result.format == .day)
        #expect(result.unused == [2])
        #expect(result.frames[2] == nil)
    }

    @Test func theWeekFallsBackWhenItWouldFoldACardDatedToday() {
        // Deux cartes datées du jour trop hautes pour la rangée 1 aux côtés des messages : en Journée, elles
        // trouvent place dans la rangée 2.
        var items = evening
        items[4].isPriority = true
        items[5].isPriority = true
        let result = layout(items) { item, width in
            switch item {
            case 4, 5: 200
            default: eveningIdeal(item, width)
            }
        }
        #expect(result.format == .day)
        #expect(!result.folded.contains(4) && !result.folded.contains(5))
    }

    @Test func theFirstRowGivesTheLightsTheWidestColumn() {
        let first = HomeGridFit.widths(total: Self.size.width, fractions: HomeGridFit.firstRowFractions,
                                       used: [true, true, true], spacing: 16)
        #expect(first[0] > first[1] && first[1] == first[2])
        // Une ligne de pièce tient : picto, nom (104 au plus), curseur d'au moins 100 pt, interrupteur.
        #expect(first[0] - 32 - 40 - 104 - 60 - 3 * 12 >= 100)
    }

    @Test func theWeekIsKeptAtExactlyItsMinimumHeight() {
        // Rangée 1 à 257 pt : 545 pt de rangées laissent 545 - 257 - 16 = 272 pt à la bande, juste assez.
        let exact = HomeGridFit.layout(items: evening, width: Self.size.width, height: 545, spacing: 16,
                                       preferred: .week, ideal: eveningIdeal)
        #expect(exact.format == .week)
        #expect(exact.secondRowHeight == HomeGridFit.weekMinimumHeight)
        #expect(exact.frames[2]?.height == HomeGridFit.weekMinimumHeight)
        let below = HomeGridFit.layout(items: evening, width: Self.size.width, height: 544, spacing: 16,
                                       preferred: .week, ideal: eveningIdeal)
        #expect(below.format == .day)
    }

    @Test func keepsWeekRule() {
        #expect(HomeGridFit.keepsWeek(weekHeight: 300, foldsPriorityCard: false))
        #expect(!HomeGridFit.keepsWeek(weekHeight: HomeGridFit.weekMinimumHeight - 1, foldsPriorityCard: false))
        #expect(!HomeGridFit.keepsWeek(weekHeight: 400, foldsPriorityCard: true))
    }

    @Test func atNightTheMessageIsMeasuredAtTheFullWidthItIsGiven() {
        // Format Journée, lampes en rangée 1, rien qui coule : messages et agenda prennent toute la rangée 2. Le
        // message (deux lignes sous 400 pt, une seule au-delà) doit être mesuré à 984 pt.
        var calls: [CGFloat] = []
        let items = [Item(role: .wide), Item(role: .main), Item(role: .main, isFlexible: true)]
        let result = layout(items, preferred: .day) { item, width in
            switch item {
            case 0:
                return 232
            case 1:
                calls.append(width)
                return width < 400 ? 110 : 70
            default:
                return nil
            }
        }
        #expect(calls.contains(984))
        #expect(result.frames[1]?.width == 984)
        #expect(result.frames[1]?.height == 70)
        #expect(result.frames[2]?.minY == CGFloat(248 + 70 + 16))
    }

    @Test func noMoreThanSevenCardsEvenWhenAnEighthWouldFit() {
        // Lampes, message, agenda et six demi-cartes qui coulent (format Journée) : sept cartes au plus.
        let items = [Item(role: .wide), Item(role: .main), Item(role: .main, isFlexible: true)]
            + Array(repeating: Item(role: .flow), count: 6)
        let result = layout(items, preferred: .day) { item, _ in
            switch item {
            case 0: 260
            case 1: 70
            case 2: nil
            default: 120
            }
        }
        #expect(result.frames.count == HomeGridFit.maxCards)
        #expect(!result.folded.isEmpty)
    }

    @Test func withoutLightsTheSecondRowTakesEverything() {
        let items = [Item(role: .wide), Item(role: .main), Item(role: .main, isFlexible: true)]
        let result = layout(items, preferred: .day) { item, _ in
            switch item {
            case 0: 0
            case 1: 70
            default: nil
            }
        }
        #expect(result.firstRowHeight == 0)
        #expect(result.secondRowHeight == Self.rows)
        #expect(result.frames[1]?.minY == 0)
        #expect(result.frames[0] == nil)
    }

    @Test func aLoneCardDatedTodayIsKeptAndAFullCardIsNotFolded() {
        let ideals: [[CGFloat?]] = [[250, 250, 250], [260, 260, 260], [100, 100, 100]]
        let plain = HomeGridFit.fitWithoutLoneHalfCards(ideals: ideals, heights: [300, 300, 300], spacing: 16)
        #expect(plain.columns.map { $0.map(\.item) } == [[0], [1], []])
        #expect(plain.folded == [2])
        let dated = HomeGridFit.fitWithoutLoneHalfCards(ideals: ideals, priority: [false, false, true],
                                                        heights: [300, 300, 300], spacing: 16)
        #expect(dated.columns.map { $0.map(\.item) } == [[2], [0], [1]])
        #expect(dated.folded.isEmpty)
    }

    @Test func theNextCardTakesThePlaceOfAFoldedLoneCard() {
        let ideals: [[CGFloat?]] = [[100], [250], [120]]
        let fit = HomeGridFit.fitWithoutLoneHalfCards(ideals: ideals, heights: [300], spacing: 16, limit: 1)
        #expect(fit.columns[0].map(\.item) == [1])
        #expect(fit.folded == [0, 2])
        // Une carte souple n'est jamais repliée pour ce motif.
        let flexible = HomeGridFit.fitWithoutLoneHalfCards(ideals: [[nil]], heights: [300], spacing: 16)
        #expect(flexible.columns[0].map(\.item) == [0])
    }

    @Test func theLimitFoldsTheLastCardsButKeepsCardsDatedToday() {
        let ideals = [[CGFloat?]](repeating: [100], count: 3)
        let fit = HomeGridFit.fit(ideals: ideals, priority: [false, false, true], heights: [400], spacing: 16, limit: 2)
        #expect(fit.columns[0].map(\.item) == [0, 2])
        #expect(fit.folded == [1])
    }

    @Test func emptyCardsDoNotCountAgainstTheLimit() {
        let ideals: [[CGFloat?]] = [[0], [100], [0], [100]]
        let fit = HomeGridFit.fit(ideals: ideals, heights: [400], spacing: 16, limit: 2)
        #expect(fit.columns[0].map(\.item) == [1, 3])
        #expect(fit.folded.isEmpty)
    }

    // MARK: Musique à droite de la bande

    /// Soirée d'Erki en format Semaine : la musique a quitté les cartes qui coulent pour la rangée 2.
    private let eveningWithMusic: [Item] = [
        Item(role: .wide), Item(role: .main), Item(role: .week), Item(role: .main, isFlexible: true),
        Item(role: .music), Item(role: .flow),
    ]

    @Test func theMusicSitsRightOfTheWeekAlignedOnTheLastColumnOfTheFirstRow() throws {
        // Anniversaires plus hauts (200) : ils ne tiennent plus sous les messages et ouvrent la dernière colonne.
        let result = layout(eveningWithMusic) { item, width in
            item == 5 ? 200 : eveningIdeal(item, width)
        }
        #expect(result.format == .week)
        let first = HomeGridFit.widths(total: Self.size.width, fractions: HomeGridFit.firstRowFractions,
                                       used: [true, true, true], spacing: 16)
        // Rangée 1 : lampes (232), messages (91), anniversaires (200). La musique n'y est plus.
        #expect(result.firstRowHeight == 232)
        let top: CGFloat = 232 + 16
        let height = Self.rows - top
        // Bords de la musique sur ceux de la dernière colonne de la rangée 1.
        let music = try #require(result.frames[4])
        let birthdays = try #require(result.frames[5])
        #expect(birthdays.minX == Self.size.width - first[2])
        #expect(music == CGRect(x: birthdays.minX, y: top, width: birthdays.width, height: height))
        #expect(result.frames[2] == CGRect(x: 0, y: top, width: Self.size.width - first[2] - 16, height: height))
        #expect(result.folded.isEmpty)
        #expect(result.unused == [3])
    }

    @Test func withTwoColumnsInTheFirstRowTheMusicTakesTheWidthOfTheSecond() throws {
        // Messages et anniversaires empilés (91 + 16 + 110) : la dernière colonne reste vide et cède sa largeur.
        let result = layout(eveningWithMusic, ideal: eveningIdeal)
        let messages = try #require(result.frames[1])
        let music = try #require(result.frames[4])
        #expect(result.frames[5]?.minX == messages.minX)
        #expect(abs(music.minX - messages.minX) < 0.001 && abs(music.width - messages.width) < 0.001)
    }

    @Test func atNightTheMusicAlignsOnTheOnlyColumnOfTheFirstRow() throws {
        // La nuit : lampes et messages seuls dans la rangée 1 (parts 1,35 et 1), musique émise pour la bande.
        var items = [Item(role: .wide), Item(role: .main), Item(role: .week), Item(role: .main, isFlexible: true),
                     Item(role: .music)]
        items[4].showsInDayFormat = false
        let result = layout(items, ideal: eveningIdeal)
        #expect(result.format == .week)
        let messages = try #require(result.frames[1])
        let music = try #require(result.frames[4])
        // Au millième près : les deux bords viennent de sommes de flottants différentes.
        #expect(abs(music.minX - messages.minX) < 0.001)
        #expect(abs(music.width - messages.width) < 0.001)
        #expect(music.maxX == Self.size.width)
        #expect(result.frames[2]?.width == Self.size.width - music.width - 16)
    }

    @Test func theMusicIsMeasuredAtTheWidthItIsGiven() {
        var widths: [CGFloat] = []
        let result = layout(eveningWithMusic) { item, width in
            if item == 4 { widths.append(width) }
            return eveningIdeal(item, width)
        }
        #expect(widths.last == result.frames[4]?.width)
    }

    @Test func aMusicCardTallerThanTheWeekIsFoldedAndTheWeekTakesTheWholeRow() {
        let result = layout(eveningWithMusic) { item, width in
            item == 4 ? 400 : eveningIdeal(item, width)
        }
        #expect(result.format == .week)
        #expect(result.folded == [4])
        #expect(result.frames[4] == nil)
        #expect(result.frames[2]?.width == Self.size.width)
    }

    @Test func inTheDayFormatTheMusicFlowsLikeAnyOtherCard() {
        let asMusic = layout(eveningWithMusic, preferred: .day, ideal: eveningIdeal)
        let asFlow = layout(evening, preferred: .day, ideal: eveningIdeal)
        #expect(asMusic.format == .day)
        #expect(asMusic.frames == asFlow.frames)
        #expect(asMusic.unused == [2])
        // Émise seulement pour accompagner la bande (la nuit), elle est écartée en format Journée.
        var companion = eveningWithMusic
        companion[4].showsInDayFormat = false
        let night = layout(companion, preferred: .day, ideal: eveningIdeal)
        #expect(night.frames[4] == nil)
        #expect(night.unused == [2, 4])
        #expect(!night.folded.contains(4))
    }

    @Test func theMusicCountsAgainstTheCardLimit() {
        // Lampes, bande, musique et quatre cartes qui coulent : sept, la cinquième est repliée.
        let items = [Item(role: .wide), Item(role: .week), Item(role: .music)]
            + Array(repeating: Item(role: .flow), count: 5)
        let result = layout(items) { item, _ in
            switch item {
            case 0: 260
            case 1: nil
            case 2: 240
            default: 60
            }
        }
        #expect(result.format == .week)
        #expect(result.frames.count == HomeGridFit.maxCards)
        #expect(result.frames[2] != nil)
        #expect(result.folded == [7])
    }

    @Test func aCardWiderThanEveryColumnIsFolded() {
        // Le gabarit donne une hauteur infinie à une carte plus large que la colonne : elle cherche ailleurs.
        let ideals: [[CGFloat?]] = [[100, .infinity, .infinity], [.infinity, .infinity, .infinity]]
        let fit = HomeGridFit.fit(ideals: ideals, heights: [0, 300, 300], spacing: 16)
        #expect(fit.folded == [0, 1])
        let narrowFits = HomeGridFit.fit(ideals: ideals, heights: [300, 300, 300], spacing: 16)
        #expect(narrowFits.columns[0].map(\.item) == [0])
        #expect(narrowFits.folded == [1])
    }
}
