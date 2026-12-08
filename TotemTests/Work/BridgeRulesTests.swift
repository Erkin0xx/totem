import Foundation
import Testing
@testable import Totem

struct BridgeRulesTests {
    let time = TimeContext.paris
    let format = FrenchFormat.paris

    private func holidays(_ years: [Int] = [2026, 2027]) -> [Date: String] {
        var map: [Date: String] = [:]
        for holiday in years.flatMap({ HolidayRules.computed(year: $0, time: time) }) { map[holiday.date] = holiday.name }
        return map
    }

    private func input(from start: String, days: Int = BridgeRules.horizonDays, holidays: [Date: String]? = nil,
                       daysOff: Set<Date> = [], partner: [CalendarEvent]? = nil, budget: Int? = nil) -> BridgeInput {
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        return BridgeInput(start: parisDay(start), days: days, holidays: holidays ?? self.holidays(), daysOff: daysOff,
                           partnerEvents: partner, budgets: budget.map { [BridgeBudget(period: everything, days: $0)] } ?? [])
    }

    private func taken(_ bridge: Bridge) -> [Date] { bridge.daysToTake }

    // MARK: Fériés en semaine

    @Test func thursdayHolidayGivesTheFriday() {
        let bridges = BridgeRules.bridges(input(from: "2026-05-11", days: 10), time: time)
        #expect(bridges.count == 1)
        let ascension = bridges[0]
        #expect(taken(ascension) == [parisDay("2026-05-15")])
        #expect(ascension.restDays == 4)
        #expect(ascension.span == DateInterval(start: parisDay("2026-05-14"), end: parisDay("2026-05-18")))
        #expect(ascension.holidayNames == ["Ascension"])
        #expect(BridgeRules.daysText(ascension, format: format) == "Vendredi 15 mai")
        #expect(BridgeRules.gainText(ascension) == "4 jours de repos pour 1 RTT")
        #expect(BridgeRules.confirmationText(ascension, format: format) == "Poser 1 RTT le vendredi 15 mai ?")
    }

    @Test func tuesdayHolidayGivesTheMonday() {
        let bridges = BridgeRules.bridges(input(from: "2026-07-06", days: 14), time: time)
        #expect(bridges.map(taken) == [[parisDay("2026-07-13")]])
        #expect(bridges.first?.restDays == 4)
        #expect(bridges.first?.holidayNames == ["14 juillet"])
    }

    @Test func wednesdayHolidayCostsTwoDays() {
        let bridges = BridgeRules.bridges(input(from: "2026-11-02", days: 14), time: time)
        // Lundi et mardi ou jeudi et vendredi : 5 jours pour 2, le plus tôt est gardé.
        #expect(bridges.map(taken) == [[parisDay("2026-11-09"), parisDay("2026-11-10")]])
        #expect(bridges.first?.ratio == 2.5)
    }

    @Test func mondayHolidayIsNotABridge() {
        // Lundi de Pentecôte 2026 : déjà un long week-end, rien de rentable autour.
        let bridges = BridgeRules.bridges(input(from: "2026-05-18", days: 14), time: time)
        #expect(bridges.isEmpty)
    }

    @Test func plainWeeksAreNeverProposed() {
        let none = BridgeRules.bridges(input(from: "2026-09-01", days: 60, holidays: [:]), time: time)
        #expect(none.isEmpty)
    }

    // MARK: Enchaînements

    @Test func christmasAndNewYearChain() {
        let bridges = BridgeRules.bridges(input(from: "2026-12-09", days: 40), time: time)
        let chain = bridges.first { $0.holidayNames.contains("1er janvier") }
        #expect(chain?.daysToTake == ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31"].map(parisDay))
        #expect(chain?.restDays == 10)
        #expect(chain?.holidayNames == ["Jour de Noël", "1er janvier"])
        #expect(chain.map { BridgeRules.daysText($0, format: format) } == "Du 28 au 31 décembre")
        #expect(chain.map { BridgeRules.holidaysText($0) } == "Jour de Noël et 1er janvier")
        #expect(chain?.runs(time: time) == [DateInterval(start: parisDay("2026-12-28"), end: parisDay("2027-01-01"))])
    }

    @Test func twoHolidaysInOneWeekKeepTheBestAndTheLongest() {
        // Semaine fictive à deux fériés, mardi 2 et jeudi 4 mars 2027.
        let fictive = [parisDay("2027-03-02"): "Férié A", parisDay("2027-03-04"): "Férié B"]
        let bridges = BridgeRules.bridges(input(from: "2027-02-27", days: 9, holidays: fictive), time: time)
        #expect(bridges.count == 2)
        #expect(bridges[0].daysToTake == [parisDay("2027-03-01")])
        #expect(bridges[0].restDays == 4)
        let longest = bridges[1]
        #expect(longest.daysToTake == ["2027-03-01", "2027-03-03", "2027-03-05"].map(parisDay))
        #expect(longest.restDays == 9)
        #expect(longest.runs(time: time).count == 3)
        #expect(BridgeRules.daysText(longest, format: format) == "Lundi 1er mars, mercredi 3 mars et vendredi 5 mars")
        #expect(BridgeRules.confirmationText(longest, format: format)
                == "Poser 3 RTT lundi 1er mars, mercredi 3 mars et vendredi 5 mars ?")
    }

    @Test func mayClusterOffersTheFridayAndTheLongWeek() {
        let bridges = BridgeRules.bridges(input(from: "2026-04-27", days: 30), time: time)
        // Un seul groupe du 1er au 17 mai : le plus rentable (vendredi 15) et le plus long (du 4 au 7).
        #expect(bridges.map(\.cost) == [4, 1])
        #expect(bridges[0].daysToTake.first == parisDay("2026-05-04"))
        #expect(bridges[0].restDays == 10)
        #expect(bridges[1].daysToTake == [parisDay("2026-05-15")])
    }

    // MARK: Budget et jours déjà posés

    @Test func budgetLimitsTheCost() {
        let christmas = input(from: "2026-12-09", days: 40, budget: 3)
        #expect(!BridgeRules.bridges(christmas, time: time).contains { $0.holidayNames.contains("1er janvier") })
        let empty = input(from: "2026-05-11", days: 10, budget: 0)
        #expect(BridgeRules.bridges(empty, time: time).isEmpty)
    }

    @Test func eachYearHasItsOwnBudget() {
        let now = iso("2027-09-15T10:00:00+02:00")
        var settings = WorkSettings()
        settings.rtt = LeaveAllowance(entitlement: 20, takenOutsideAgenda: 20)
        // 2027 épuisée, mais 2028 a ses 20 droits moins le RTT déjà posé le 4 février.
        let posted = LeaveDay(day: parisDay("2028-02-04"), kind: .rtt, amount: 1)
        var overview = WorkOverview(leaveDays: [posted], holidays: holidays([2027, 2028]), loadedAt: now)
        let budgets = WorkOverviewRules.budgets(overview: overview, settings: settings, isDemo: false, now: now, time: time)
        #expect(budgets.map(\.days) == [0, 19])
        #expect(budgets.first?.period.start == parisDay("2027-01-01"))
        #expect(budgets.last?.period.start == parisDay("2028-01-01"))
        overview.daysOff = [parisDay("2028-02-04")]
        let bridges = WorkOverviewRules.bridges(overview: overview, settings: settings, isDemo: false, now: now, time: time)
        #expect(bridges.contains { $0.holidayNames.contains("Ascension") })
        #expect(bridges.allSatisfy { $0.daysToTake.allSatisfy { $0 >= parisDay("2028-01-01") } })
        // Le pont du 11 novembre 2027 tombe sur l'année épuisée.
        #expect(!bridges.contains { $0.holidayNames.contains("11 novembre") })

        settings.rtt.entitlement = 3
        settings.rtt.takenOutsideAgenda = 3
        let tight = WorkOverviewRules.bridges(overview: overview, settings: settings, isDemo: false, now: now, time: time)
        #expect(!tight.isEmpty)
        #expect(tight.allSatisfy { $0.cost <= 2 })
    }

    @Test func beforeTrackingStartsOnlyTheTrackedYearsAreBudgeted() {
        let now = iso("2026-12-08T10:00:00+01:00")
        var settings = WorkSettings()
        settings.rtt = LeaveAllowance(entitlement: 1)
        let overview = WorkOverview(holidays: holidays(), loadedAt: now)
        let budgets = WorkOverviewRules.budgets(overview: overview, settings: settings, isDemo: false, now: now, time: time)
        #expect(budgets.map(\.period.start) == [parisDay("2027-01-01"), parisDay("2028-01-01")])
        #expect(WorkOverviewRules.budgets(overview: overview, settings: WorkSettings(), isDemo: false, now: now,
                                          time: time).isEmpty)
    }

    @Test func budgetCountsOnlyTheDaysInItsPeriod() {
        let period = DateInterval(start: parisDay("2026-01-01"), end: parisDay("2027-01-01"))
        let straddling = Bridge(daysToTake: [parisDay("2026-12-31"), parisDay("2027-01-04")],
                                span: DateInterval(start: parisDay("2026-12-31"), end: parisDay("2027-01-05")),
                                restDays: 5, holidayNames: [], partnerFree: nil)
        #expect(BridgeBudget(period: period, days: 1).allows(straddling))
        #expect(!BridgeBudget(period: period, days: 0).allows(straddling))
    }

    @Test func alreadyPostedDaysAreNotProposedAgain() {
        let posted = input(from: "2026-05-11", days: 20, daysOff: [parisDay("2026-05-15")])
        #expect(BridgeRules.bridges(posted, time: time).isEmpty)
    }

    // MARK: Sa copine

    @Test func partnerFreeBridgesComeFirst() {
        let partner = [timedEvent("Travail", "2026-05-15T09:00:00+02:00", hours: 8, partner: true)]
        let bridges = BridgeRules.bridges(input(from: "2026-05-11", days: 70, partner: partner), time: time)
        #expect(bridges.map(taken) == [[parisDay("2026-07-13")], [parisDay("2026-05-15")]])
        #expect(bridges.map(\.partnerFree) == [true, false])
    }

    @Test func withoutPartnerCalendarThereIsNoPriority() {
        let bridges = BridgeRules.bridges(input(from: "2026-05-11", days: 70), time: time)
        #expect(bridges.map(taken) == [[parisDay("2026-05-15")], [parisDay("2026-07-13")]])
        #expect(bridges.allSatisfy { $0.partnerFree == nil })
    }

    @Test func partnerAvailabilityRule() {
        let day = parisDay("2026-05-15")
        #expect(PartnerAvailability.isFree(on: day, events: [], time: time))
        #expect(PartnerAvailability.isFree(on: day, events: [timedEvent("Dentiste", "2026-05-15T10:00:00+02:00", hours: 1)],
                                           time: time))
        #expect(!PartnerAvailability.isFree(on: day, events: [allDayEvent("Télétravail", "2026-05-15")], time: time))
        #expect(!PartnerAvailability.isFree(on: day, events: [timedEvent("Garde de nuit", "2026-05-15T20:00:00+02:00", hours: 10)],
                                            time: time))
        let both = [allDayEvent("Travail", "2026-05-15"), allDayEvent("Congés", "2026-05-14", "2026-05-17")]
        #expect(PartnerAvailability.isFree(on: day, events: both, time: time))
        #expect(PartnerAvailability.isLeave("CP Léa"))
        #expect(PartnerAvailability.isLeave("Off"))
        #expect(!PartnerAvailability.isLeave("Offrande"))
        #expect(!PartnerAvailability.isWork("Réunion parents"))
        // Un événement de travail la veille au soir ne déborde pas sur le jour.
        #expect(PartnerAvailability.isFree(on: day, events: [timedEvent("Travail", "2026-05-14T18:00:00+02:00", hours: 2)],
                                           time: time))
    }
}
