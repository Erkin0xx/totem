import Foundation
import Testing
@testable import Totem

struct HomeHeaderRulesTests {
    let time = TimeContext.paris
    let bins = BinReminder(collectionDay: parisDay("2026-12-10"), rules: [BinSettings.defaultRules[1]],
                           isCollectionToday: false)

    private func context(at now: String, bins: BinReminder? = nil, events: [CalendarEvent] = [],
                         evening: Bool = false, wake: WallClock? = nil, off: Bool = false,
                         wakeElsewhere: Bool = false) -> HomeContextPill? {
        HomeHeaderRules.context(now: iso(now), bins: bins, events: events, isEvening: evening, wake: wake,
                                morningIsOff: off, wakeShownElsewhere: wakeElsewhere, time: time)
    }

    @Test func neverMoreThanFourPills() {
        let rains: [RainOutlook?] = [nil, .ongoing, .startsAt(Date(timeIntervalSince1970: 0))]
        for rain in rains {
            for context in [nil, HomeContextPill.bins(bins)] {
                for folded in [0, 1, 5] {
                    let pills = HomeHeaderRules.pills(rain: rain, context: context, foldedCount: folded)
                    #expect(pills.count <= HomeHeaderRules.maxPills)
                    #expect(pills.first == .weather)
                    #expect(pills.contains(.folded(folded)) == (folded > 0))
                }
            }
        }
        #expect(HomeHeaderRules.pills(rain: .ongoing, context: .bins(bins), foldedCount: 2)
                == [.weather, .rain(.ongoing), .context(.bins(bins)), .folded(2)])
    }

    @Test func theFoldedPillSaysWhatItCounts() {
        #expect(HomeHeaderRules.foldedText(1) == "1 de plus")
        #expect(HomeHeaderRules.foldedText(3) == "3 de plus")
    }

    @Test func binsComeFirstOnTheEveOnly() {
        let dentist = timedEvent("Dentiste", "2026-12-09T19:30:00+01:00", hours: 1)
        #expect(context(at: "2026-12-09T19:00:00+01:00", bins: bins, events: [dentist], evening: true)
                == .bins(bins))
        // Le matin du ramassage, la pastille n'insiste plus : la règle suivante s'applique.
        var today = bins
        today.isCollectionToday = true
        #expect(context(at: "2026-12-09T19:00:00+01:00", bins: today, events: [dentist])
                == .soon(title: "Dentiste", start: dentist.start))
    }

    @Test func anAppointmentWithinTheHour() {
        let meeting = timedEvent("Point projet", "2026-12-09T14:00:00+01:00", hours: 1)
        #expect(context(at: "2026-12-09T13:05:00+01:00", events: [meeting])
                == .soon(title: "Point projet", start: meeting.start))
        #expect(context(at: "2026-12-09T12:59:00+01:00", events: [meeting]) == nil)
        // Commencé : plus « bientôt ».
        #expect(context(at: "2026-12-09T14:01:00+01:00", events: [meeting]) == nil)
        // Les journées entières ne comptent pas.
        let allDay = allDayEvent("Télétravail", "2026-12-09")
        #expect(context(at: "2026-12-09T08:00:00+01:00", events: [allDay]) == nil)
    }

    @Test func theEveningShowsWhatMattersTomorrowMorning() {
        let dentist = timedEvent("Dentiste", "2026-12-10T08:45:00+01:00", hours: 1)
        let lunch = timedEvent("Déjeuner", "2026-12-10T12:30:00+01:00", hours: 1)
        let now = "2026-12-09T20:00:00+01:00"
        #expect(context(at: now, events: [dentist, lunch], evening: true, wake: WallClock(hour: 7, minute: 15))
                == .wake(WallClock(hour: 7, minute: 15)))
        #expect(context(at: now, events: [dentist, lunch], evening: true) == .morning(title: "Dentiste", start: dentist.start))
        // Le réveil déjà affiché ailleurs : le rendez-vous, pour ne pas écrire deux fois la même heure.
        #expect(context(at: now, events: [dentist], evening: true, wake: WallClock(hour: 7, minute: 15),
                        wakeElsewhere: true) == .morning(title: "Dentiste", start: dentist.start))
        // Après midi : pas un rendez-vous du matin.
        #expect(context(at: now, events: [lunch], evening: true) == nil)
        // Jour de repos (RTT, congé, férié) : l'heure du réveil se tait, le dentiste du matin reste.
        #expect(context(at: now, events: [dentist], evening: true, wake: WallClock(hour: 7, minute: 15), off: true)
                == .morning(title: "Dentiste", start: dentist.start))
        #expect(context(at: now, events: [lunch], evening: true, wake: WallClock(hour: 7, minute: 15), off: true)
                == nil)
        // Pas le soir : rien.
        #expect(context(at: "2026-12-09T15:00:00+01:00", events: [dentist]) == nil)
    }

    @Test func afterMidnightTheMorningIsTheSameDay() {
        let dentist = timedEvent("Dentiste", "2026-12-10T08:45:00+01:00", hours: 1)
        #expect(context(at: "2026-12-10T00:30:00+01:00", events: [dentist], evening: true)
                == .morning(title: "Dentiste", start: dentist.start))
    }

    @Test func theWakeActionSaysWhichMorning() {
        let wake = WallClock(hour: 7, minute: 15)
        #expect(HomeHeaderRules.wakeText(first: wake, isLoaded: true, now: iso("2026-12-09T21:00:00+01:00"),
                                         time: time) == "Demain 7:15")
        #expect(HomeHeaderRules.wakeText(first: wake, isLoaded: true, now: iso("2026-12-09T11:00:00+01:00"),
                                         time: time) == "Demain 7:15")
        // Avant 4 h, le réveil visé est celui de ce matin.
        #expect(HomeHeaderRules.wakeText(first: wake, isLoaded: true, now: iso("2026-12-10T01:30:00+01:00"),
                                         time: time) == "7:15")
        #expect(HomeHeaderRules.wakeText(first: nil, isLoaded: true, now: iso("2026-12-09T21:00:00+01:00"),
                                         time: time) == "Aucun réveil")
        #expect(HomeHeaderRules.wakeText(first: wake, isLoaded: false, now: iso("2026-12-09T21:00:00+01:00"),
                                         time: time) == "Réveil")
    }

    @Test func eveningFollowsTheDisplayedMomentOrTheClock() {
        let now = iso("2026-12-09T15:00:00+01:00")
        #expect(HomeHeaderRules.isEvening(period: .evening, now: now, time: time))
        #expect(HomeHeaderRules.isEvening(period: .night, now: now, time: time))
        #expect(!HomeHeaderRules.isEvening(period: .day, now: now, time: time))
        #expect(!HomeHeaderRules.isEvening(period: nil, now: now, time: time))
        #expect(HomeHeaderRules.isEvening(period: nil, now: iso("2026-12-09T18:00:00+01:00"), time: time))
        #expect(HomeHeaderRules.isEvening(period: nil, now: iso("2026-12-10T02:00:00+01:00"), time: time))
    }
}
