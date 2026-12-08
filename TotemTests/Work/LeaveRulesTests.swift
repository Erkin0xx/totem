import Foundation
import Testing
@testable import Totem

/// Événement « toute la journée » du premier au dernier jour inclus, à Paris.
func allDayEvent(_ title: String, _ first: String, _ last: String? = nil, partner: Bool = false) -> CalendarEvent {
    let time = TimeContext.paris
    let days = DayStatusRules.days(from: iso(first + "T12:00:00+01:00"), through: iso((last ?? first) + "T12:00:00+01:00"),
                                   time: time)
    return CalendarEvent(id: "\(title)-\(first)-\(partner)", title: title, start: days.start, end: days.end, isAllDay: true,
                         calendarId: partner ? "copine" : "perso", isPartner: partner)
}

func timedEvent(_ title: String, _ start: String, hours: Double, partner: Bool = false) -> CalendarEvent {
    let begin = iso(start)
    return CalendarEvent(id: "\(title)-\(start)", title: title, start: begin, end: begin.addingTimeInterval(hours * 3600),
                         isAllDay: false, calendarId: partner ? "copine" : "perso", isPartner: partner)
}

func parisDay(_ text: String) -> Date {
    TimeContext.paris.startOfDay(iso(text + "T12:00:00+01:00"))
}

struct LeaveRulesTests {
    let time = TimeContext.paris
    let now = iso("2026-12-08T10:00:00+01:00")

    private func holidays(_ years: Int...) -> Set<Date> {
        Set(years.flatMap { HolidayRules.computed(year: $0, time: time) }.map(\.date))
    }

    private func days(_ events: [CalendarEvent], period: LeavePeriodKind = .calendarYear) -> [LeaveDay] {
        let window = LeaveRules.period(period, containing: now, time: time)
        return LeaveRules.leaveDays(from: events, in: window, holidays: holidays(2025, 2026, 2027), time: time)
    }

    // MARK: Titres

    @Test func fullDayTitlesAreExact() {
        #expect(LeaveRules.parse(title: "RTT")?.kind == .rtt)
        #expect(LeaveRules.parse(title: "RTT")?.isHalfDay == false)
        #expect(LeaveRules.parse(title: " cp ")?.kind == .cp)
        #expect(LeaveRules.parse(title: "JTT") == nil)
        #expect(LeaveRules.parse(title: "Limoges") == nil)
        #expect(LeaveRules.parse(title: "RTT Barcelone") == nil)
        #expect(LeaveRules.parse(title: nil) == nil)
    }

    @Test func halfDayMarkers() {
        for title in ["RTT matin", "RTT après-midi", "rtt Apres-midi", "1/2 RTT", "Demi RTT", "RTT ½"] {
            #expect(LeaveRules.parse(title: title)?.kind == .rtt, "\(title)")
            #expect(LeaveRules.parse(title: title)?.isHalfDay == true, "\(title)")
        }
        #expect(LeaveRules.parse(title: "CP matin")?.kind == .cp)
    }

    // MARK: Périodes

    @Test func calendarYearPeriod() {
        let period = LeaveRules.period(.calendarYear, containing: now, time: time)
        #expect(period.start == parisDay("2026-01-01"))
        #expect(period.end == parisDay("2027-01-01"))
    }

    @Test func juneToMayPeriodStraddlesTwoYears() {
        let december = LeaveRules.period(.juneToMay, containing: now, time: time)
        #expect(december.start == parisDay("2026-06-01"))
        #expect(december.end == parisDay("2027-06-01"))
        let march = LeaveRules.period(.juneToMay, containing: iso("2027-03-10T10:00:00+01:00"), time: time)
        #expect(march == december)
        let lastDayOfMay = LeaveRules.period(.juneToMay, containing: iso("2026-05-31T23:30:00+02:00"), time: time)
        #expect(lastDayOfMay.start == parisDay("2025-06-01"))
        #expect(LeaveRules.years(of: december, time: time) == [2026, 2027])
    }

    // MARK: Décompte

    @Test func takenUpcomingAndRemaining() {
        let events = [
            allDayEvent("RTT", "2025-12-29"),
            allDayEvent("RTT", "2026-03-13"),
            allDayEvent("RTT", "2026-12-08"),
            allDayEvent("RTT", "2026-12-18"),
            allDayEvent("RTT", "2026-12-21", "2026-12-23"),
            allDayEvent("RTT matin", "2026-12-30"),
            allDayEvent("RTT", "2026-12-11", partner: true),
        ]
        let allowance = LeaveAllowance(entitlement: 20, takenOutsideAgenda: 2, period: .calendarYear)
        let balance = LeaveRules.balance(.rtt, allowance: allowance, days: days(events), now: now, time: time)
        #expect(balance.taken == 4)
        #expect(balance.upcoming == 4.5)
        #expect(balance.remaining == 16)
        #expect(balance.freeToPlan == 11.5)
        #expect(LeaveRules.summary(balance) == "RTT : 16 sur 20 restants")
        #expect(LeaveRules.upcomingText(balance) == "dont 4,5 posés à venir")
        #expect(LeaveRules.periodText(balance, time: time) == "Année 2026")
    }

    @Test func onlyWorkingDaysCount() {
        // Du lundi 13 au dimanche 19 juillet : le 14 juillet et le week-end ne comptent pas.
        let events = [allDayEvent("CP", "2026-07-13", "2026-07-19")]
        let leave = days(events, period: .juneToMay)
        #expect(leave.map(\.day) == ["2026-07-13", "2026-07-15", "2026-07-16", "2026-07-17"].map(parisDay))
    }

    @Test func halfDaysAddUpButNeverExceedOneDay() {
        let events = [
            allDayEvent("RTT matin", "2026-12-15"),
            allDayEvent("RTT après-midi", "2026-12-15"),
            allDayEvent("RTT", "2026-12-16"),
            allDayEvent("1/2 RTT", "2026-12-16"),
            timedEvent("RTT", "2026-12-17T14:00:00+01:00", hours: 4),
            timedEvent("CP", "2026-12-19T09:00:00+01:00", hours: 3),
        ]
        let leave = days(events)
        #expect(leave.first { $0.day == parisDay("2026-12-15") }?.amount == 1)
        #expect(leave.first { $0.day == parisDay("2026-12-16") }?.amount == 1)
        #expect(leave.first { $0.day == parisDay("2026-12-17") }?.amount == 0.5)
        // Samedi : pas un jour ouvré.
        #expect(!leave.contains { $0.day == parisDay("2026-12-19") })
    }

    @Test func cpPeriodIgnoresThePreviousPeriod() {
        let events = [allDayEvent("CP", "2026-05-20"), allDayEvent("CP", "2026-06-02"), allDayEvent("CP", "2027-05-31")]
        let window = DateInterval(start: parisDay("2026-01-01"), end: parisDay("2027-07-01"))
        let leave = LeaveRules.leaveDays(from: events, in: window, holidays: holidays(2026, 2027), time: time)
        let allowance = LeaveAllowance(entitlement: 25, carryOver: 3, period: .juneToMay)
        let balance = LeaveRules.balance(.cp, allowance: allowance, days: leave, now: now, time: time)
        #expect(balance.total == 28)
        #expect(balance.taken == 1)
        #expect(balance.upcoming == 1)
        #expect(LeaveRules.periodText(balance, time: time) == "Juin 2026 à mai 2027")
    }

    // MARK: Textes

    @Test func frenchPluralsAndOverrun() {
        let period = LeaveRules.period(.calendarYear, containing: now, time: time)
        let one = LeaveBalance(kind: .rtt, period: period, total: 20, taken: 19, upcoming: 1)
        #expect(LeaveRules.remainingText(one) == "1 sur 20 restant")
        #expect(LeaveRules.upcomingText(one) == "dont 1 posé à venir")
        let over = LeaveBalance(kind: .cp, period: period, total: 20, taken: 22, upcoming: 0)
        #expect(LeaveRules.remainingText(over) == "2 de dépassement sur 20")
        #expect(LeaveRules.upcomingText(over) == nil)
        #expect(LeaveRules.amountText(14.5) == "14,5")
        #expect(LeaveRules.amountText(3) == "3")
    }

    @Test func demoAllowanceOnlyWhenNothingIsEntered() {
        var settings = WorkSettings()
        #expect(WorkOverviewRules.allowance(.rtt, settings: settings, isDemo: false) == nil)
        #expect(WorkOverviewRules.allowance(.rtt, settings: settings, isDemo: true)?.entitlement == 20)
        settings.rtt.entitlement = 12
        #expect(WorkOverviewRules.allowance(.rtt, settings: settings, isDemo: true)?.entitlement == 12)
    }

    @Test func settingsDecodeTolerantly() throws {
        let data = Data(#"{"rtt":{"entitlement":20},"sites":[{"url":"https://client.fr/"}],"checkMinutes":"x"}"#.utf8)
        let settings = try JSONDecoder().decode(WorkSettings.self, from: data)
        #expect(settings.rtt.entitlement == 20)
        #expect(settings.rtt.period == .calendarYear)
        #expect(settings.cp.period == .juneToMay)
        #expect(settings.checkMinutes == 15)
        #expect(settings.sites.map(\.label) == ["client.fr"])
    }

    @Test func overviewMarksPostedDaysOffAndKeepsPartnerEvents() {
        let events = [
            allDayEvent("RTT", "2026-12-18"),
            allDayEvent("JTT", "2026-12-22"),
            allDayEvent("Limoges", "2026-12-23"),
            allDayEvent("Travail", "2026-12-24", partner: true),
        ]
        let window = WorkOverviewRules.window(now: now, settings: WorkSettings(), time: time)
        let overview = WorkOverviewRules.make(events: events, holidays: HolidayRules.computed(year: 2026, time: time),
                                              window: window, hasPartnerCalendar: true, partnerName: "Léa",
                                              calendarReadable: true, now: now, time: time)
        #expect(overview.daysOff == [parisDay("2026-12-18"), parisDay("2026-12-22")])
        #expect(overview.partnerEvents?.count == 1)
        #expect(overview.holidays[parisDay("2026-12-25")] == "Jour de Noël")
        #expect(window.start == parisDay("2026-01-01"))
        #expect(window.end >= parisDay("2027-12-09"))
    }
}
