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

    @Test func adaptationOffIsExactlyTheFirstVersion() {
        let fixed = HomeLayoutRules.plan(for: nil as HomeMoment?)
        #expect(fixed.main == [.messages, .lights, .agenda])
        #expect(fixed.side == [.music, .bins, .birthdays, .energy, .waze])
    }

    @Test func daytimeKeepsTheFirstVersionOrderWithTheSkyLast() {
        let day = plan(.day)
        #expect(day.main == [.messages, .lights, .agenda])
        #expect(day.side == [.music, .bins, .sport, .birthdays, .importantDates, .outings, .energy, .waze, .trips, .sunsetSky])
        #expect(!plan(.day, off: true).side.contains(.trips))
        #expect(!plan(.evening).side.contains(.trips))
        #expect(plan(.day, off: true).side.last == .sunsetSky)
    }

    @Test func wazeStaysOnTheMorningOfADayAwayButNotWhenWorkingFromHome() {
        #expect(plan(.morning, day: .away).side.contains(.waze))
        #expect(!plan(.morning, day: .remote).side.contains(.waze))
        #expect(plan(.morning, day: .remote).main == plan(.morning).main)
    }

    @Test func morningPutsWeatherAgendaAndDepartureFirst() {
        let office = plan(.morning)
        #expect(office.main == [.messages, .agenda, .lights])
        #expect(Array(office.side.prefix(3)) == [.waze, .today, .trips])
        let dayOff = plan(.morning, off: true)
        #expect(dayOff.main == [.messages, .lights, .agenda])
        #expect(dayOff.side.first == .today)
        #expect(!dayOff.side.contains(.waze))
    }

    @Test func eveningShowsLightsMusicAndTheSky() {
        let evening = plan(.evening)
        #expect(evening.main == [.messages, .lights, .agenda])
        #expect(Array(evening.side.prefix(2)) == [.music, .sunsetSky])
        #expect(!evening.side.contains(.waze))
        #expect(!evening.side.contains(.today))
    }

    @Test func nightIsBare() {
        let night = plan(.night)
        #expect(night.main == [.messages, .lights, .agenda])
        #expect(night.side == [.bins])
    }

    @Test func absenceKeepsMessagesLightsAndEnergy() {
        for period in DayPeriod.allCases {
            let absent = plan(period, absent: true)
            #expect(absent.main == [.messages, .lights])
            #expect(absent.side == [.energy])
        }
    }

    @Test func weekendOutingsShowDuringTheDayAndTheEveningOnly() {
        #expect(HomeCardSlot.outings.column == .side)
        #expect(plan(.day).side.contains(.outings))
        #expect(plan(.day, off: true).side.contains(.outings))
        #expect(plan(.evening).side.contains(.outings))
        #expect(!plan(.morning).side.contains(.outings))
        #expect(!plan(.morning, off: true).side.contains(.outings))
        #expect(!plan(.night).side.contains(.outings))
        for period in DayPeriod.allCases {
            #expect(!plan(period, absent: true).side.contains(.outings))
        }
        #expect(!HomeLayoutPlan.firstVersion.side.contains(.outings))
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

    @Test func bothRowsUsedKeepTheSameHeight() {
        // Toute la largeur, le dock par-dessus : 984 x 728, en-tête de 96, rangées de 300.
        let rows = HomeGridFit.rows(rowHeight: 300, spacing: 16, firstRowUsed: true, secondRowUsed: true)
        #expect(rows == HomeGridFit.Rows(firstRowHeight: 300, secondRowOffset: 316, mainHeight: 300,
                                         flowHeights: [300, 300, 300]))
    }

    @Test func theFullWidthContentKeepsRowsOf300AndWidensTheColumns() {
        // Sans barre verticale, l'accueil prend 984 pt sur 1024 : rangées inchangées, colonnes plus larges.
        let size = HomeGridFit.referenceSize
        #expect(HomeGridFit.rowHeight(height: size.height, headerHeight: 96, spacing: 16) == 300)
        #expect(HomeGridFit.rowHeight(height: 100, headerHeight: 96, spacing: 16) == 0)
        let first = HomeGridFit.widths(total: size.width, fractions: [1.35, 1], used: [true, true], spacing: 16)
        let rounded: [CGFloat] = first.map { ($0 * 10).rounded() / 10 }
        #expect(rounded == [556.1, 411.9])
        let second = HomeGridFit.widths(total: size.width, fractions: [1, 1, 1], used: [true, true, true], spacing: 16)
        #expect(second.allSatisfy { abs($0 - 317.3) < 0.1 })
        // Trois tuiles de lampe d'au moins 140 pt dans l'emplacement large, remplissage de 20 compris.
        #expect((first[0] - 40 - 2 * 12) / 3 >= 140)
    }

    @Test func anEmptyRowGivesItsHeightToTheOther() {
        let firstOnly = HomeGridFit.rows(rowHeight: 300, spacing: 16, firstRowUsed: true, secondRowUsed: false)
        #expect(firstOnly.firstRowHeight == 616)
        #expect(firstOnly.flowHeights == [616, 0, 0])
        let secondOnly = HomeGridFit.rows(rowHeight: 300, spacing: 16, firstRowUsed: false, secondRowUsed: true)
        #expect(secondOnly.secondRowOffset == 0)
        #expect(secondOnly.mainHeight == 616)
        #expect(secondOnly.flowHeights == [0, 616, 616])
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

    private func placement(hasWide: Bool, measure: ([CGFloat]) -> HomeGridFit.Ideals) -> HomeGridFit.Placement {
        HomeGridFit.placement(total: HomeGridFit.referenceSize.width, rowHeight: 300, spacing: 16, firstRow: [1.35, 1], secondRow: [1, 1, 1],
                              hasWide: hasWide, flowPriority: [], measure: measure)
    }

    @Test func atNightTheMessageIsMeasuredAtTheFullWidthItIsGiven() {
        // Lampes en rangée 1, rien qui coule ; colonne principale : message (deux lignes à 317 pt, une seule
        // au-delà de 400) puis agenda souple. La colonne principale prend les 984 pt : le message doit y être
        // mesuré, sinon il garde la hauteur de deux lignes et laisse un vide au-dessus de l'agenda.
        var calls: [[CGFloat]] = []
        let result = placement(hasWide: true) { widths in
            calls.append(widths)
            return HomeGridFit.Ideals(flow: [], main: [[widths[1] < 400 ? 110 : 70], [nil]])
        }
        #expect(calls.count == 2)
        #expect(result.second == [984, 0, 0])
        #expect(result.measured[1] == 984)
        #expect(result.main.columns[0].first == HomeGridFit.Slot(item: 0, y: 0, height: 70))
        #expect(result.main.columns[0].last == HomeGridFit.Slot(item: 1, y: 86, height: 214))
    }

    @Test func aFirstMeasureAtTheRightWidthsIsKept() {
        // Toutes les colonnes occupées : une seule mesure.
        var calls = 0
        let result = placement(hasWide: true) { _ in
            calls += 1
            return HomeGridFit.Ideals(flow: [[200, 200, 200], [300, 300, 300], [300, 300, 300]], main: [[200]])
        }
        #expect(calls == 1)
        #expect(result.measured == [result.first[1]] + result.second)
        #expect(result.flow.columns.map(\.count) == [1, 1, 1])
    }

    @Test func aRemeasureThatChangesTheColumnsIsDropped() {
        // Sans lampes : la carte qui coule tient dans la colonne étroite, qui prend alors toute la rangée 1.
        // Mesurée à 984 pt, elle ne tiendrait plus que dans la colonne 2 de la rangée 2 : les largeurs changent
        // encore, la seconde mesure ne vaut pas. On garde la première, plus étroite.
        let result = placement(hasWide: false) { widths in
            HomeGridFit.Ideals(flow: [[widths[0] > 800 ? 400 : 200, 400, 400]], main: [[100]])
        }
        #expect(result.measured[0] < 500)
        let column: CGFloat = 952 / 3
        #expect(Array(result.measured.dropFirst()) == [column, column, column])
        #expect(result.flow.columns[0].map(\.item) == [0])
        #expect(result.first == [0, 984])
    }

    @Test func noMoreThanSevenCardsEvenWhenAnEighthWouldFit() {
        // Matin ou soir : lampes, message, agenda et cinq demi-cartes qui coulent ; six places, sept cartes au plus.
        let half: [CGFloat?] = [130, 130, 130]
        let result = placement(hasWide: true) { _ in
            HomeGridFit.Ideals(flow: Array(repeating: half, count: 5), main: [[70], [nil]])
        }
        let placed = 1 + result.main.columns.joined().count + result.flow.columns.joined().count
        #expect(placed == HomeGridFit.maxCards)
        #expect(result.flow.folded == [4])
        // Sans lampes, une carte de plus pourrait couler, mais elle resterait seule dans sa colonne : repliée.
        let withoutLights = placement(hasWide: false) { _ in
            HomeGridFit.Ideals(flow: Array(repeating: half, count: 6), main: [[70], [nil]])
        }
        #expect(withoutLights.flow.columns.joined().count == 4)
        #expect(withoutLights.flow.folded == [4, 5])
    }

    @Test func aHalfCardLeftAloneInItsColumnIsFoldedAndTheColumnGivesItsWidth() {
        // Matin : deux demi-cartes dans la colonne étroite, le Soleil (130) seul dans la colonne 2 de la rangée 2.
        // Étiré à 300, il serait vide aux trois cinquièmes : il est replié, la colonne principale prend la rangée.
        let result = placement(hasWide: true) { _ in
            HomeGridFit.Ideals(flow: [[140, 140, 140], [140, 140, 140], [130, 130, 130]], main: [[70], [nil]])
        }
        #expect(result.flow.folded == [2])
        #expect(result.flow.columns[0].map(\.item) == [0, 1])
        #expect(result.second == [984, 0, 0])
        #expect(result.measured[1] == 984)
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
