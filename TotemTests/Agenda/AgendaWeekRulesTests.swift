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

    @Test func linesFillTheHeightWithoutCap() {
        // Lignes de 62 espacées de 6 : cinq tiennent dans 334 pt, rien ne plafonne à trois.
        #expect(AgendaWeekRules.lineCapacity(height: 334, lineHeight: 62, spacing: 6) == 5)
        #expect(AgendaWeekRules.lineCapacity(height: 333, lineHeight: 62, spacing: 6) == 4)
        #expect(AgendaWeekRules.lineCapacity(height: 20, lineHeight: 42, spacing: 6) == 0)
        #expect(AgendaWeekRules.lineCapacity(height: .infinity, lineHeight: 62, spacing: 6) == .max)
        let tall = AgendaWeekRules.eventLines(count: 5, height: 334)
        #expect(tall == .init(twoLineTitles: true, shown: 5, more: 0))
    }

    @Test func titlesOnOneLineOnlyWhenTheBandIsLow() {
        // Deux rendez-vous sur deux lignes : 130 pt. En dessous, titres sur une ligne.
        #expect(AgendaWeekRules.eventLines(count: 2, height: 130).twoLineTitles)
        let low = AgendaWeekRules.eventLines(count: 2, height: 129)
        #expect(!low.twoLineTitles)
        #expect(low.shown == 2)
        #expect(low.lineHeight == AgendaWeekRules.oneLineHeight)
    }

    @Test func nMoreTakesTheLastPlaceNeverAboveEmptySpace() {
        // 200 pt, cinq rendez-vous : deux sur deux lignes puis « 3 de plus », trois sur une ligne puis « 2 de plus ».
        let tight = AgendaWeekRules.eventLines(count: 5, height: 200)
        #expect(tight == .init(twoLineTitles: false, shown: 3, more: 2))
        // 180 pt, trois rendez-vous : une ligne par titre les montre tous plutôt que « 1 de plus ».
        #expect(AgendaWeekRules.eventLines(count: 3, height: 180) == .init(twoLineTitles: false, shown: 3, more: 0))
        // 165 pt et quatre rendez-vous : sur deux lignes, un seul puis « 3 de plus » ; une ligne par titre en
        // montre deux, puis « 2 de plus ».
        let crowded = AgendaWeekRules.eventLines(count: 4, height: 165)
        #expect(crowded == .init(twoLineTitles: false, shown: 2, more: 2))
        // 400 pt et huit rendez-vous : cinq sur deux lignes, tous les huit sur une.
        #expect(AgendaWeekRules.eventLines(count: 8, height: 400) == .init(twoLineTitles: false, shown: 8, more: 0))
        // Cinq rendez-vous dans 400 pt : tous tiennent sur deux lignes, qui restent préférées.
        #expect(AgendaWeekRules.eventLines(count: 5, height: 400) == .init(twoLineTitles: true, shown: 5, more: 0))
        // Sous chaque configuration, ce qui reste vide est plus court qu'un rendez-vous.
        for height in stride(from: CGFloat(48), through: 400, by: 7) {
            for count in 1...8 {
                let fit = AgendaWeekRules.eventLines(count: count, height: height)
                let rows = CGFloat(fit.shown) * (fit.lineHeight + AgendaWeekRules.lineSpacing)
                let used = rows + (fit.more > 0 ? AgendaWeekRules.oneLineHeight : -AgendaWeekRules.lineSpacing)
                #expect(used <= height + 0.5, "hauteur \(height), \(count) rendez-vous")
                if fit.more > 0 {
                    #expect(height - used < fit.lineHeight + AgendaWeekRules.lineSpacing,
                            "place vide au-dessus de « N de plus » : hauteur \(height), \(count) rendez-vous")
                }
                #expect(fit.shown + fit.more == count)
            }
        }
    }

    @Test func multiDayEventShowsOnEachOfItsDays() {
        // Du jeudi 9 h au samedi 17 h.
        let trip = timedEvent("Séminaire", "2026-12-10T09:00:00+01:00", hours: 56)
        let holidays = allDayEvent("Vacances", "2026-12-14", "2026-12-15")
        let week = days(events: [trip, holidays])
        #expect(week[1].events.map(\.title) == ["Séminaire"])
        #expect(week[2].events.map(\.title) == ["Séminaire"])
        #expect(week[3].events.map(\.title) == ["Séminaire"])
        #expect(week[4].events.isEmpty)
        #expect(week[5].events.map(\.title) == ["Vacances"])
        #expect(week[6].events.map(\.title) == ["Vacances"])
        #expect(AgendaWeekRules.eventTime(trip, on: week[1].date, time: time) == .start(trip.start))
        #expect(AgendaWeekRules.eventTime(trip, on: week[2].date, time: time) == .allDay)
        #expect(AgendaWeekRules.eventTime(trip, on: week[3].date, time: time) == .until(trip.end))
        #expect(AgendaWeekRules.eventTime(holidays, on: week[6].date, time: time) == .allDay)
    }

    @Test func daylightSavingChangeKeepsSevenCalendarDays() {
        // Passage à l'heure d'été le dimanche 28 mars 2027 : la journée dure 23 h.
        let saturday = iso("2027-03-26T10:00:00+01:00")
        let week = AgendaWeekRules.days(now: saturday, events: [], statuses: [], holidays: [], birthdays: [],
                                        bins: BinSettings(), forecasts: [], time: time)
        #expect(week.count == 7)
        #expect(week.map(\.dayNumber) == [26, 27, 28, 29, 30, 31, 1])
        #expect(week[3].date == parisDay("2027-03-29"))
        let evening = timedEvent("Dîner", "2027-03-29T20:00:00+02:00", hours: 2)
        let withEvent = AgendaWeekRules.days(now: saturday, events: [evening], statuses: [], holidays: [],
                                             birthdays: [], bins: BinSettings(), forecasts: [], time: time)
        #expect(withEvent[3].events.map(\.title) == ["Dîner"])
        #expect(withEvent[2].events.isEmpty)
    }
}
