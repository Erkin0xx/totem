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
        #expect(Array(office.side.prefix(2)) == [.today, .waze])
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

struct HomeColumnFitTests {
    @Test func everythingFitsInOrder() {
        let heights = HomeColumnFit.heights(ideals: [100, 200, nil], available: 600, spacing: 10)
        #expect(heights == [100, 200, 280])
    }

    @Test func aCardThatDoesNotFitIsFoldedAndSmallerOnesStillShow() {
        let heights = HomeColumnFit.heights(ideals: [300, 250, 80], available: 420, spacing: 16)
        #expect(heights == [300, 0, 80])
    }

    @Test func flexibleCardNeedsItsMinimum() {
        let folded = HomeColumnFit.heights(ideals: [110, 50, 300, nil], available: 560, spacing: 18)
        #expect(folded == [110, 50, 300, 0])
        let shown = HomeColumnFit.heights(ideals: [110, nil, 300], available: 712, spacing: 18)
        #expect(abs(shown[1] - CGFloat(712 - 110 - 300 - 36)) < 0.01)
    }

    @Test func emptyCardsTakeNoSpacing() {
        let heights = HomeColumnFit.heights(ideals: [44, 0, 200, 0, 100], available: 400, spacing: 16)
        #expect(heights == [44, 0, 200, 0, 100])
        #expect(heights.reduce(0, +) + 2 * 16 <= 400)
    }

    @Test func totalNeverExceedsTheScreen() {
        let ideals: [CGFloat?] = [110, 52, nil, 300, 120, 90, 240]
        let heights = HomeColumnFit.heights(ideals: ideals, available: 712, spacing: 18)
        let shown = heights.filter { $0 > 0 }
        #expect(shown.reduce(0, +) + CGFloat(shown.count - 1) * 18 <= 712.5)
    }
}
