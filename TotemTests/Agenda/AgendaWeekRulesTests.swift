import Foundation
import Testing
@testable import Totem

struct AgendaWeekRulesTests {
    let time = TimeContext.paris
    /// Mercredi 9 décembre 2026, 10 h.
    let now = iso("2026-12-09T10:00:00+01:00")

    private func days(events: [CalendarEvent] = [], statuses: [DayStatus] = [], holidays: [Holiday] = [],
                      birthdays: [Birthday] = [], forecasts: [DayForecast] = []) -> [AgendaDay] {
        AgendaWeekRules.days(now: now, events: events, statuses: statuses, holidays: holidays, birthdays: birthdays,
                             bins: BinSettings(), forecasts: forecasts, time: time)
    }

    private func status(_ kind: DayStatusKind, _ day: String) -> DayStatus {
        DayStatus(id: "\(kind)-\(day)", kind: kind, interval: time.dayInterval(containing: parisDay(day)),
                  isOwnedByTotem: true)
    }

    @Test func sevenDaysFromToday() {
        let week = days()
        #expect(week.count == 7)
        #expect(week.first?.date == parisDay("2026-12-09"))
        #expect(week.first?.isToday == true)
        #expect(week.dropFirst().allSatisfy { !$0.isToday })
        #expect(week.map(\.dayNumber) == [9, 10, 11, 12, 13, 14, 15])
        #expect(week.map(\.isWeekend) == [false, false, false, true, true, false, false])
        #expect(week[0].weekday == .wednesday)
    }

    @Test func eventsGoToTheirDayWithoutStatusesAndPastOnes() {
        let past = timedEvent("Café", "2026-12-09T08:00:00+01:00", hours: 1)
        let later = timedEvent("Point projet", "2026-12-09T14:00:00+01:00", hours: 1)
        let morning = timedEvent("Dentiste", "2026-12-10T08:45:00+01:00", hours: 1)
        let allDay = allDayEvent("Anniversaire mariage", "2026-12-10")
        let jtt = allDayEvent("JTT", "2026-12-10")
        let week = days(events: [past, later, morning, allDay, jtt], statuses: [status(.jtt, "2026-12-10")])
        #expect(week[0].events.map(\.title) == ["Point projet"])
        // Journées entières d'abord ; le statut posé en journée n'est pas une ligne, il est le statut du jour.
        #expect(week[1].events.map(\.title) == ["Anniversaire mariage", "Dentiste"])
        #expect(week[1].tag == .status(.jtt))
        #expect(week[1].tag?.label == "Télétravail")
    }

    @Test func statusWinsOverAHolidayAndBridgesAreFound() {
        // Ascension 2027 : jeudi 6 mai ; vendredi 7 mai, pont.
        let ascension = Holiday(date: parisDay("2027-05-06"), name: "Ascension")
        #expect(AgendaWeekRules.isBridge(parisDay("2027-05-07"), holidays: [ascension], time: time))
        #expect(!AgendaWeekRules.isBridge(parisDay("2027-05-05"), holidays: [ascension], time: time))
        #expect(!AgendaWeekRules.isBridge(parisDay("2027-05-08"), holidays: [ascension], time: time))
        // Mardi férié : le lundi est un pont.
        let tuesday = Holiday(date: parisDay("2026-12-15"), name: "Férié de test")
        #expect(AgendaWeekRules.isBridge(parisDay("2026-12-14"), holidays: [tuesday], time: time))
        #expect(AgendaWeekRules.tag(on: parisDay("2026-12-15"), statuses: [], holidays: [tuesday], time: time)
                == .holiday("Férié de test"))
        #expect(AgendaWeekRules.tag(on: parisDay("2026-12-14"), statuses: [status(.cp, "2026-12-14")],
                                    holidays: [tuesday], time: time) == .status(.cp))
        #expect(AgendaDayTag.status(.cp).label == "Congé")
        #expect(AgendaDayTag.bridge.label == "Pont")
    }

    @Test func birthdaysBinsAndWeather() {
        let birthday = Birthday(id: "lea", name: "Léa", date: parisDay("2026-12-11"), age: 30)
        let forecast = DayForecast(date: parisDay("2026-12-10"), minC: 2, maxC: 9, weatherCode: 3)
        let week = days(birthdays: [birthday], forecasts: [forecast])
        #expect(week[2].birthdays == [birthday])
        #expect(week[1].forecast == forecast)
        // Bac jaune le jeudi, bac vert le mardi.
        #expect(week[1].bins.map(\.label) == ["Bac jaune"])
        #expect(week[6].bins.map(\.label) == ["Bac vert"])
        #expect(week[0].bins.isEmpty)
    }

    @Test func linesThatFitThenNMore() {
        // Trois lignes de 42 espacées de 6 : 138 pt.
        #expect(AgendaWeekRules.lineCapacity(height: 138, lineHeight: 42, spacing: 6) == 3)
        #expect(AgendaWeekRules.lineCapacity(height: 137, lineHeight: 42, spacing: 6) == 2)
        #expect(AgendaWeekRules.lineCapacity(height: 300, lineHeight: 42, spacing: 6) == AgendaWeekRules.maxEventLines)
        #expect(AgendaWeekRules.lineCapacity(height: 20, lineHeight: 42, spacing: 6) == 0)
        #expect(AgendaWeekRules.visibleEvents(count: 3, capacity: 3) == (3, 0))
        // Quatre rendez-vous pour trois lignes : deux, puis « 2 de plus ».
        #expect(AgendaWeekRules.visibleEvents(count: 4, capacity: 3) == (2, 2))
        #expect(AgendaWeekRules.visibleEvents(count: 2, capacity: 0) == (0, 2))
    }
}
