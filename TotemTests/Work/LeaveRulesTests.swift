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
    /// En cours d'année suivie.
    let now = iso("2027-03-10T10:00:00+01:00")

    private func holidays(_ years: Int...) -> Set<Date> {
        Set(years.flatMap { HolidayRules.computed(year: $0, time: time) }.map(\.date))
    }

    private func days(_ events: [CalendarEvent], now: Date? = nil) -> [LeaveDay] {
        let window = WorkOverviewRules.window(now: now ?? self.now, time: time)
        return LeaveRules.leaveDays(from: events, in: window, holidays: holidays(2026, 2027, 2028), time: time)
    }

    // MARK: Titres

    @Test func fullDayTitlesAreExact() {
        #expect(LeaveRules.parse(title: "RTT")?.kind == .rtt)
        #expect(LeaveRules.parse(title: "RTT")?.isHalfDay == false)
        #expect(LeaveRules.parse(title: " cp ")?.kind == .cp)
        #expect(LeaveRules.parse(title: "JTT")?.kind == .jtt)
        #expect(LeaveRules.parse(title: "limoges")?.kind == .limoges)
        #expect(LeaveRules.parse(title: "JTT matin") == nil)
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

    @Test func statusTitlesIgnoreCaseLikeTheCounter() {
        #expect(DayStatusRules.kind(ofTitle: "rtt") == .rtt)
        #expect(DayStatusRules.kind(ofTitle: " Cp ") == .cp)
        #expect(DayStatusRules.kind(ofTitle: "LIMOGES") == .limoges)
        #expect(DayStatusRules.kind(ofTitle: "RTT matin") == nil)
        let event = allDayEvent("rtt", "2027-03-19")
        let overview = WorkOverviewRules.make(events: [event], holidays: [], window: WorkOverviewRules.window(now: now, time: time),
                                              hasPartnerCalendar: false, partnerName: nil, calendarReadable: true,
                                              now: now, time: time)
        #expect(overview.daysOff == [parisDay("2027-03-19")])
        #expect(overview.leaveDays.map(\.day) == [parisDay("2027-03-19")])
    }

    // MARK: Année civile

    @Test func trackingStartsOnJanuaryFirst2027() {
        let before = iso("2026-12-08T10:00:00+01:00")
        #expect(LeaveRules.trackedYear(now: before, time: time).start == parisDay("2027-01-01"))
        #expect(LeaveRules.trackedYear(now: now, time: time).end == parisDay("2028-01-01"))
        #expect(LeaveRules.trackedYear(now: iso("2028-01-01T00:30:00+01:00"), time: time).start == parisDay("2028-01-01"))
        // Statuts posés avant le 1er janvier 2027 : jamais comptés, même un congé à cheval.
        let events = [allDayEvent("RTT", "2026-12-18"), allDayEvent("CP", "2026-12-31", "2027-01-04")]
        let leave = days(events, now: before)
        #expect(leave.map(\.day) == [parisDay("2027-01-04")])
        let counter = LeaveRules.counter(.rtt, year: LeaveRules.trackedYear(now: before, time: time), total: 20,
                                         days: leave, now: before, time: time)
        #expect(counter.taken == 0)
        #expect(counter.remaining == 20)
        #expect(LeaveRules.yearText(counter.year, time: time) == "Année 2027")
    }

    @Test func counterResetsEveryJanuaryFirst() {
        let events = [allDayEvent("RTT", "2027-12-17"), allDayEvent("RTT", "2028-01-07")]
        let january = iso("2028-01-10T10:00:00+01:00")
        let leave = days(events, now: iso("2027-12-01T10:00:00+01:00"))
        let year2028 = LeaveRules.trackedYear(now: january, time: time)
        let counter = LeaveRules.counter(.rtt, year: year2028, total: 20, days: leave, now: january, time: time)
        #expect(counter.taken == 1)
        #expect(counter.remaining == 19)
    }

    // MARK: Décompte

    @Test func takenUpcomingAndRemaining() {
        let events = [
            allDayEvent("RTT", "2026-12-29"),
            allDayEvent("RTT", "2027-02-12"),
            allDayEvent("RTT", "2027-03-10"),
            allDayEvent("RTT", "2027-03-19"),
            allDayEvent("RTT", "2027-03-22", "2027-03-24"),
            allDayEvent("RTT matin", "2027-03-30"),
            allDayEvent("RTT", "2028-01-07"),
            allDayEvent("RTT", "2027-03-11", partner: true),
        ]
        var settings = WorkSettings()
        settings.rtt = LeaveAllowance(entitlement: 20, takenOutsideAgenda: 2)
        let overview = WorkOverview(leaveDays: days(events), loadedAt: now)
        let counter = WorkOverviewRules.counter(.rtt, overview: overview, settings: settings, isDemo: false, now: now,
                                                time: time)
        #expect(counter.taken == 4)
        #expect(counter.upcoming == 4.5)
        #expect(counter.remaining == 16)
        #expect(counter.freeToPlan == 11.5)
        #expect(LeaveRules.summary(counter) == "RTT : 16 sur 20 restants")
        #expect(LeaveRules.upcomingText(counter) == "dont 4,5 posés à venir")
    }

    @Test func carryOverIsKeptWhenEnteredAndNeverAdded() {
        var settings = WorkSettings()
        settings.cp = LeaveAllowance(entitlement: 25)
        let overview = WorkOverview(leaveDays: [], loadedAt: now)
        #expect(WorkOverviewRules.counter(.cp, overview: overview, settings: settings, isDemo: false, now: now,
                                          time: time).total == 25)
        settings.cp.carryOver = 3
        #expect(WorkOverviewRules.counter(.cp, overview: overview, settings: settings, isDemo: false, now: now,
                                          time: time).total == 28)
        let old = Data(#"{"cp":{"entitlement":25,"carryOver":3,"period":"juneToMay"}}"#.utf8)
        let decoded = try? JSONDecoder().decode(WorkSettings.self, from: old)
        #expect(decoded?.cp.carryOver == 3)
        #expect(decoded?.cp.total == 28)
    }

    @Test func jttAndLimogesAreCountedWithOptionalQuota() {
        let events = [
            allDayEvent("JTT", "2027-03-01", "2027-03-03"),
            allDayEvent("JTT", "2027-03-15"),
            allDayEvent("Limoges", "2027-03-08"),
            allDayEvent("jtt", "2027-03-13"),
            timedEvent("JTT", "2027-03-16T09:00:00+01:00", hours: 8),
        ]
        var settings = WorkSettings()
        let overview = WorkOverview(leaveDays: days(events), loadedAt: now)
        let jtt = WorkOverviewRules.counter(.jtt, overview: overview, settings: settings, isDemo: false, now: now, time: time)
        // Samedi 13 : pas un jour ouvré. Réunion « JTT » à heure fixe : pas comptée.
        #expect(jtt.taken == 3)
        #expect(jtt.upcoming == 1)
        #expect(jtt.total == nil)
        #expect(LeaveRules.summary(jtt) == "JTT : 3 pris")
        #expect(LeaveRules.upcomingText(jtt) == "1 à venir")
        settings.jttQuota = 40
        let quota = WorkOverviewRules.counter(.jtt, overview: overview, settings: settings, isDemo: true, now: now, time: time)
        #expect(LeaveRules.summary(quota) == "JTT : 3 pris sur 40")
        let limoges = WorkOverviewRules.counter(.limoges, overview: overview, settings: settings, isDemo: false, now: now,
                                                time: time)
        #expect(limoges.taken == 1)
        #expect(LeaveRules.upcomingText(limoges) == "Aucun à venir")
    }

    @Test func onlyWorkingDaysCount() {
        // Du lundi 12 au dimanche 18 juillet 2027 : le 14 juillet et le week-end ne comptent pas.
        let leave = days([allDayEvent("CP", "2027-07-12", "2027-07-18")])
        #expect(leave.map(\.day) == ["2027-07-12", "2027-07-13", "2027-07-15", "2027-07-16"].map(parisDay))
    }

    @Test func halfDaysAddUpButNeverExceedOneDay() {
        let events = [
            allDayEvent("RTT matin", "2027-03-15"),
            allDayEvent("RTT après-midi", "2027-03-15"),
            allDayEvent("RTT", "2027-03-16"),
            allDayEvent("1/2 RTT", "2027-03-16"),
            timedEvent("RTT après-midi", "2027-03-17T14:00:00+01:00", hours: 4),
            timedEvent("CP", "2027-03-18T09:00:00+01:00", hours: 1),
            timedEvent("CP matin", "2027-03-20T09:00:00+01:00", hours: 3),
        ]
        let leave = days(events)
        #expect(leave.first { $0.day == parisDay("2027-03-15") }?.amount == 1)
        #expect(leave.first { $0.day == parisDay("2027-03-16") }?.amount == 1)
        #expect(leave.first { $0.day == parisDay("2027-03-17") }?.amount == 0.5)
        // Une réunion « CP » à heure fixe ne décompte rien.
        #expect(!leave.contains { $0.day == parisDay("2027-03-18") })
        // Samedi : pas un jour ouvré.
        #expect(!leave.contains { $0.day == parisDay("2027-03-20") })
    }

    // MARK: Textes

    @Test func frenchPluralsAndOverrun() {
        let year = LeaveRules.trackedYear(now: now, time: time)
        let one = StatusCounter(kind: .rtt, year: year, total: 20, taken: 19, upcoming: 1)
        #expect(LeaveRules.summary(one) == "RTT : 1 sur 20 restant")
        #expect(LeaveRules.upcomingText(one) == "dont 1 posé à venir")
        let over = StatusCounter(kind: .cp, year: year, total: 20, taken: 22, upcoming: 0)
        #expect(LeaveRules.summary(over) == "CP : 2 de dépassement sur 20")
        #expect(LeaveRules.upcomingText(over) == "Aucun posé à venir")
        let noRights = StatusCounter(kind: .cp, year: year, total: nil, taken: 2, upcoming: 0)
        #expect(LeaveRules.summary(noRights) == "CP : 2 pris")
        #expect(LeaveRules.amountText(14.5) == "14,5")
        #expect(LeaveRules.amountText(3) == "3")
    }

    @Test func demoAllowanceOnlyWhenNothingIsEntered() {
        var settings = WorkSettings()
        #expect(WorkOverviewRules.allowance(.rtt, settings: settings, isDemo: false) == nil)
        #expect(WorkOverviewRules.allowance(.rtt, settings: settings, isDemo: true)?.entitlement == 20)
        #expect(WorkOverviewRules.allowance(.jtt, settings: settings, isDemo: true) == nil)
        settings.rtt.entitlement = 12
        #expect(WorkOverviewRules.allowance(.rtt, settings: settings, isDemo: true)?.entitlement == 12)
    }

    @Test func settingsDecodeTolerantly() throws {
        let data = Data(#"{"rtt":{"entitlement":20},"limogesQuota":24,"sites":[{"url":42},{"url":"https://client.fr/"},{}],"checkMinutes":"x","alertLightId":"x"}"#.utf8)
        let settings = try JSONDecoder().decode(WorkSettings.self, from: data)
        #expect(settings.rtt.entitlement == 20)
        #expect(settings.jttQuota == nil)
        #expect(settings.limogesQuota == 24)
        #expect(settings.checkMinutes == 15)
        // Les sites illisibles sont ignorés un par un, pas toute la liste.
        #expect(settings.sites.map(\.label) == ["client.fr"])
    }

    @Test func overviewMarksPostedDaysOffAndKeepsPartnerEvents() {
        let before = iso("2026-12-08T10:00:00+01:00")
        let events = [
            allDayEvent("RTT", "2026-12-18"),
            allDayEvent("JTT", "2026-12-22"),
            allDayEvent("Limoges", "2026-12-23"),
            allDayEvent("Travail", "2026-12-24", partner: true),
        ]
        let window = WorkOverviewRules.window(now: before, time: time)
        let overview = WorkOverviewRules.make(events: events, holidays: HolidayRules.computed(year: 2026, time: time),
                                              window: window, hasPartnerCalendar: true, partnerName: "Léa",
                                              calendarReadable: true, now: before, time: time)
        // JTT (télétravail) et Limoges sont des jours travaillés. Le RTT de 2026 compte pour les ponts, pas au compteur.
        #expect(overview.daysOff == [parisDay("2026-12-18")])
        #expect(overview.leaveDays.isEmpty)
        #expect(overview.partnerEvents?.count == 1)
        #expect(overview.holidays[parisDay("2026-12-25")] == "Jour de Noël")
        #expect(window.start == parisDay("2026-12-08"))
        #expect(window.end == parisDay("2028-01-01"))
        #expect(LeaveRules.years(of: window, time: time) == [2026, 2027])
    }
}
