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

    @Test func fourteenDaysFromTodayFiveAtATime() {
        let week = days()
        #expect(AgendaWeekRules.dayCount == 14)
        #expect(AgendaWeekRules.visibleDayCount == 5)
        #expect(week.count == 14)
        #expect(week.first?.date == parisDay("2026-12-09"))
        #expect(week.first?.isToday == true)
        #expect(week.dropFirst().allSatisfy { !$0.isToday })
        #expect(week.map(\.dayNumber) == [9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22])
        #expect(week.prefix(7).map(\.isWeekend) == [false, false, false, true, true, false, false])
        #expect(week[0].weekday == .wednesday)
    }

    @Test func theNextWeekIsAlwaysWithinReach() {
        // Quel que soit le jour, le dimanche de la semaine suivante est dans la bande : un lundi, c'est son dernier jour.
        for offset in 0..<7 {
            let day = time.startOfDay(now, offsetDays: offset)
            let band = AgendaWeekRules.days(now: day, events: [], statuses: [], holidays: [], birthdays: [],
                                            bins: BinSettings(), forecasts: [], time: time)
            // Dimanche de la semaine en cours, puis celui de la semaine suivante, sept jours plus loin.
            let thisSunday = band.firstIndex { $0.weekday == .sunday } ?? band.count
            #expect(thisSunday + 7 < band.count, "\(band[0].weekday)")
            if band[0].weekday == .monday { #expect(band.last?.weekday == .sunday) }
        }
    }

    @Test func theBandComesBackToTodayAfterAMinuteWithoutTouch() {
        let today = parisDay("2026-12-09")
        let later = parisDay("2026-12-14")
        let touched = iso("2026-12-09T10:00:00+01:00")
        // Sur aujourd'hui, ou jamais défilée : rien à faire.
        #expect(!AgendaWeekRules.returnsToToday(leading: nil, today: today, lastActivity: touched,
                                                now: touched.addingTimeInterval(3_600)))
        #expect(!AgendaWeekRules.returnsToToday(leading: today, today: today, lastActivity: touched,
                                                now: touched.addingTimeInterval(3_600)))
        // Défilée : elle attend une minute pleine sans toucher.
        #expect(!AgendaWeekRules.returnsToToday(leading: later, today: today, lastActivity: touched,
                                                now: touched.addingTimeInterval(59)))
        #expect(AgendaWeekRules.returnsToToday(leading: later, today: today, lastActivity: touched,
                                               now: touched.addingTimeInterval(60)))
        // VoiceOver : la bande a bougé par une action, sans toucher ; la minute part de ce déplacement.
        let moved = touched.addingTimeInterval(600)
        #expect(!AgendaWeekRules.returnsToToday(leading: later, today: today, lastActivity: touched,
                                                lastBandMove: moved, now: moved.addingTimeInterval(59)))
        #expect(AgendaWeekRules.returnsToToday(leading: later, today: today, lastActivity: touched,
                                               lastBandMove: moved, now: moved.addingTimeInterval(60)))
        // Un toucher plus récent que le déplacement compte aussi.
        #expect(!AgendaWeekRules.returnsToToday(leading: later, today: today, lastActivity: moved.addingTimeInterval(30),
                                                lastBandMove: moved, now: moved.addingTimeInterval(60)))
        // Changement de jour : la tête de la bande est passée, retour tout de suite.
        let tomorrow = parisDay("2026-12-10")
        #expect(AgendaWeekRules.returnsToToday(leading: today, today: tomorrow, lastActivity: touched,
                                               now: touched))
    }

    @Test func voiceOverTurnsFiveDaysAtATimeWithinTheBand() {
        let today = parisDay("2026-12-09")
        func leading(_ from: String, _ pages: Int) -> Date {
            AgendaWeekRules.leadingDay(from: parisDay(from), pages: pages, today: today, time: time)
        }
        #expect(leading("2026-12-09", 1) == parisDay("2026-12-14"))
        // La dernière tête possible garde cinq colonnes pleines : le 18, pour une bande du 9 au 22.
        #expect(leading("2026-12-14", 1) == parisDay("2026-12-18"))
        #expect(leading("2026-12-18", 1) == parisDay("2026-12-18"))
        #expect(leading("2026-12-18", -1) == parisDay("2026-12-13"))
        #expect(leading("2026-12-11", -1) == today)
        #expect(leading("2026-12-09", -1) == today)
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
        let five = Array(repeating: CGFloat(62), count: 5)
        #expect(AgendaWeekRules.fitEvents(heights: five, moreHeight: 16, available: 334) == (5, 0))
        #expect(AgendaWeekRules.fitEvents(heights: five, moreHeight: 16, available: .infinity) == (5, 0))
    }

    @Test func titlesOnOneLineOnlyWhenTheBandIsLow() {
        // Deux rendez-vous à titre sur deux lignes : 130 pt. En dessous, titres sur une ligne.
        #expect(AgendaWeekRules.titleLines(height: 130) == 2)
        #expect(AgendaWeekRules.titleLines(height: 129) == 1)
    }

    @Test func todayOnErkisIPadShowsThreeAppointmentsThenOneMore() {
        // Mesures relevées sur l'iPad (simulateur, matin de démo) : colonne d'aujourd'hui de 166,75 pt, quatre
        // rendez-vous dont « Journée Télétravail ». Titres courts sur une ligne (36,5 pt), « Appel banque » sur
        // deux (57 pt), ligne « N de plus » de 16 pt. Avec des lignes comptées à 42 ou 62 pt, seuls deux
        // passaient, puis « 2 de plus » au-dessus d'un vide où le troisième tenait.
        let heights: [CGFloat] = [36.5, 36.5, 57, 36.5]
        let fit = AgendaWeekRules.fitEvents(heights: heights, moreHeight: 16, available: 166.75)
        #expect(fit == (3, 1))
        let used = 36.5 + 36.5 + 57 + 3 * AgendaWeekRules.lineSpacing + 16
        #expect(used <= 166.75)
        // Le quatrième à la place de « 1 de plus » ne tiendrait pas.
        #expect(heights.reduce(0, +) + 3 * AgendaWeekRules.lineSpacing > 166.75)
    }

    @Test func nMoreTakesTheLastPlaceNeverAboveEmptySpace() {
        #expect(AgendaWeekRules.fitEvents(heights: [], moreHeight: 16, available: 100) == (0, 0))
        #expect(AgendaWeekRules.fitEvents(heights: [57, 57], moreHeight: 16, available: 40) == (0, 2))
        // Pour toute hauteur et tout mélange de titres courts et longs : ce qui est montré tient, et le rendez-vous
        // suivant ne tiendrait pas au-dessus de « N de plus ».
        let mixes: [[CGFloat]] = [[36.5, 57, 36.5, 36.5, 57], [57, 57, 57], [36.5, 36.5, 36.5, 36.5, 36.5, 36.5]]
        for heights in mixes {
            for available in stride(from: CGFloat(20), through: 400, by: 3.25) {
                let fit = AgendaWeekRules.fitEvents(heights: heights, moreHeight: 16, available: available)
                #expect(fit.shown + fit.more == heights.count)
                let stack = heights.prefix(fit.shown).reduce(0, +)
                    + AgendaWeekRules.lineSpacing * CGFloat(max(0, fit.shown - 1))
                guard fit.more > 0 else {
                    #expect(stack <= available + 0.5)
                    continue
                }
                let used = stack + (fit.shown > 0 ? AgendaWeekRules.lineSpacing : 0) + 16
                if fit.shown > 0 { #expect(used <= available + 0.5, "\(heights) dans \(available)") }
                let next = stack + (fit.shown > 0 ? AgendaWeekRules.lineSpacing : 0) + heights[fit.shown]
                    + AgendaWeekRules.lineSpacing + 16
                #expect(next > available + 0.5, "place vide au-dessus de « N de plus » : \(heights) dans \(available)")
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

    @Test func daylightSavingChangeKeepsCalendarDays() {
        // Passage à l'heure d'été le dimanche 28 mars 2027 : la journée dure 23 h.
        let saturday = iso("2027-03-26T10:00:00+01:00")
        let week = AgendaWeekRules.days(now: saturday, events: [], statuses: [], holidays: [], birthdays: [],
                                        bins: BinSettings(), forecasts: [], time: time)
        #expect(week.count == AgendaWeekRules.dayCount)
        #expect(week.map(\.dayNumber) == [26, 27, 28, 29, 30, 31, 1, 2, 3, 4, 5, 6, 7, 8])
        #expect(AgendaWeekRules.leadingDay(from: week[0].date, pages: 1, today: week[0].date, time: time)
                == parisDay("2027-03-31"))
        #expect(week[3].date == parisDay("2027-03-29"))
        let evening = timedEvent("Dîner", "2027-03-29T20:00:00+02:00", hours: 2)
        let withEvent = AgendaWeekRules.days(now: saturday, events: [evening], statuses: [], holidays: [],
                                             birthdays: [], bins: BinSettings(), forecasts: [], time: time)
        #expect(withEvent[3].events.map(\.title) == ["Dîner"])
        #expect(withEvent[2].events.isEmpty)
    }
}
