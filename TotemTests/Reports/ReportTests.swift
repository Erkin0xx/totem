import Foundation
import Testing
@testable import Totem

struct HouseLogTests {
    private let time = TimeContext.paris

    private func observe(_ presence: PresenceState, lightsOn: Int? = 0) -> HouseObservation {
        HouseObservation(presence: presence, lightsOn: lightsOn)
    }

    @Test func durationsAreSplitAtParisMidnight() {
        var log = HouseLog()
        let start = iso("2026-12-08T23:55:00+01:00")
        HouseLogRules.record(observe(.absent, lightsOn: 2), at: start, into: &log, time: time)
        HouseLogRules.record(observe(.absent, lightsOn: 2), at: start.addingTimeInterval(600), into: &log, time: time)
        #expect(log.days["2026-12-08"]?.absentSeconds == 300)
        #expect(log.days["2026-12-09"]?.absentSeconds == 300)
        #expect(log.days["2026-12-09"]?.lightsAwaySeconds == 300)
        #expect(log.days["2026-12-08"]?.presentSeconds == 0)
    }

    @Test func gapsLongerThanTenMinutesAreNotAttributed() {
        var log = HouseLog()
        let start = iso("2026-12-08T10:00:00+01:00")
        HouseLogRules.record(observe(.present), at: start, into: &log, time: time)
        HouseLogRules.record(observe(.present), at: start.addingTimeInterval(3600), into: &log, time: time)
        #expect((log.days["2026-12-08"]?.presentSeconds ?? 0) == 0)
        HouseLogRules.record(observe(.present), at: start.addingTimeInterval(3660), into: &log, time: time)
        #expect(log.days["2026-12-08"]?.presentSeconds == 60)
    }

    @Test func dstDaysLastTwentyThreeAndTwentyFiveHours() {
        let spring = HouseLogRules.split(from: iso("2027-03-28T00:00:00+01:00"), to: iso("2027-03-29T00:00:00+02:00"), time: time)
        #expect(spring.map(\.key) == ["2027-03-28"])
        let springSeconds: TimeInterval = spring.first?.seconds ?? 0
        #expect(springSeconds == 82_800)
        let autumn = HouseLogRules.split(from: iso("2026-10-24T23:00:00+02:00"), to: iso("2026-10-26T01:00:00+01:00"), time: time)
        #expect(autumn.map(\.key) == ["2026-10-24", "2026-10-25", "2026-10-26"])
        #expect(autumn[1].seconds == 25 * 3600)
    }

    @Test func modesAndSitesCountOnTransitionsOnly() {
        var log = HouseLog()
        var observation = HouseObservation(presence: .present)
        let site = UUID()
        var now = iso("2026-12-08T22:00:00+01:00")
        HouseLogRules.record(observation, at: now, into: &log, time: time)
        observation.isGoodNight = true
        observation.downSiteIds = [site]
        for _ in 0..<5 {
            now.addTimeInterval(60)
            HouseLogRules.record(observation, at: now, into: &log, time: time)
        }
        observation.isFireplace = true
        now.addTimeInterval(60)
        HouseLogRules.record(observation, at: now, into: &log, time: time)
        let day = log.days["2026-12-08"]
        #expect(day?.goodNights == 1)
        #expect(day?.siteIncidents == 1)
        #expect(day?.fireplaceSessions == 1)
        #expect(day?.siteDownSeconds == 300)
    }

    @Test func recipeCountsAfterFiveMinutesOfCooking() {
        var log = HouseLog()
        let gratin = HouseObservation.Cooking(recipeId: UUID(), title: "Gratin dauphinois")
        var observation = HouseObservation(presence: .present, cooking: gratin)
        var now = iso("2026-12-08T19:00:00+01:00")
        for _ in 0...4 {
            HouseLogRules.record(observation, at: now, into: &log, time: time)
            now.addTimeInterval(60)
        }
        #expect(log.days["2026-12-08"]?.recipes == nil || log.days["2026-12-08"]?.recipes.isEmpty == true)
        for _ in 0..<10 {
            HouseLogRules.record(observation, at: now, into: &log, time: time)
            now.addTimeInterval(60)
        }
        #expect(log.days["2026-12-08"]?.recipes == ["Gratin dauphinois"])
        observation.cooking = nil
        HouseLogRules.record(observation, at: now, into: &log, time: time)
        #expect(log.memory.cookingRecipeId == nil)
    }

    @Test func timersAreCountedOnceOnTheirDay() {
        var log = HouseLog()
        let timer = HouseObservation.FinishedTimer(id: UUID(), endedAt: iso("2026-12-07T12:30:00+01:00"))
        let observation = HouseObservation(presence: .present, finishedTimers: [timer])
        HouseLogRules.record(observation, at: iso("2026-12-08T10:00:00+01:00"), into: &log, time: time)
        HouseLogRules.record(observation, at: iso("2026-12-08T10:01:00+01:00"), into: &log, time: time)
        #expect(log.days["2026-12-07"]?.timers == 1)
    }

    @Test func energyIsStoredOnItsOwnDay() {
        var log = HouseLog()
        let observation = HouseObservation(energyDays: [
            .init(day: iso("2026-12-07T00:00:00+01:00"), kWh: 12.4),
            .init(day: iso("2026-11-30T00:00:00+01:00"), kWh: 13.1),
        ])
        #expect(HouseLogRules.record(observation, at: iso("2026-12-08T10:00:00+01:00"), into: &log, time: time))
        #expect(log.days["2026-12-07"]?.energyKWh == 12.4)
        #expect(log.days["2026-11-30"]?.energyKWh == 13.1)
        #expect(!HouseLogRules.record(observation, at: iso("2026-12-08T10:01:00+01:00"), into: &log, time: time))
    }

    @Test func incompleteEnergyDaysWaitToBeComplete() {
        func day(_ date: String, kWh: Double, missing: Int = 0, curve: Bool = true) -> EnergyDay {
            EnergyDay(date: iso(date), points: [], totalKWh: kWh, missingSlots: missing, hasCurve: curve)
        }
        #expect(HouseLogRules.energyDays(from: nil).isEmpty)
        let partial = EnergySummary(day: day("2026-12-07T00:00:00+01:00", kWh: 4.2, missing: 30),
                                    reference: day("2026-11-30T00:00:00+01:00", kWh: 13.1), pricePerKWh: 0.2)
        #expect(HouseLogRules.energyDays(from: partial) == [.init(day: iso("2026-11-30T00:00:00+01:00"), kWh: 13.1)])
        // Sans courbe de charge, le total journalier d'Enedis vaut pour la journée entière.
        let dailyOnly = EnergySummary(day: day("2026-12-07T00:00:00+01:00", kWh: 12.4, missing: 48, curve: false),
                                      reference: nil, pricePerKWh: 0.2)
        #expect(HouseLogRules.energyDays(from: dailyOnly) == [.init(day: iso("2026-12-07T00:00:00+01:00"), kWh: 12.4)])
    }

    @Test func logIsBoundedToThirteenMonths() {
        var log = HouseLog(days: ["2025-11-07": HouseLogDay(), "2025-11-08": HouseLogDay(), "2026-12-01": HouseLogDay()])
        HouseLogRules.prune(&log, now: iso("2026-12-08T10:00:00+01:00"), time: time)
        #expect(log.days.keys.sorted() == ["2025-11-08", "2026-12-01"])
    }

    @Test func savedLogSurvivesUnreadableDays() throws {
        let json = """
        {"days": {"2026-12-07": {"energyKWh": 12.5, "timers": 2}, "2026-12-08": "illisible"}, "memory": {"wasGoodNight": true}}
        """
        let log = try JSONDecoder().decode(HouseLog.self, from: Data(json.utf8))
        #expect(log.days.count == 1)
        #expect(log.days["2026-12-07"]?.timers == 2)
        #expect(log.days["2026-12-07"]?.presentSeconds == 0)
        #expect(log.memory.wasGoodNight)
    }
}

struct ReportRulesTests {
    private let time = TimeContext.paris

    @Test func weekRunsMondayToSundayInParis() {
        let week = ReportRules.period(.week, containing: iso("2026-12-06T23:30:00+01:00"), time: time)
        #expect(week.start == iso("2026-11-30T00:00:00+01:00"))
        #expect(week.end == iso("2026-12-07T00:00:00+01:00"))
        #expect(week.key == "week-2026-11-30")
        // Lundi 0 h 10 à Paris (dimanche soir en UTC) : la semaine terminée est bien celle du 30 novembre.
        let monday = ReportRules.lastCompleted(.week, now: iso("2026-12-07T00:10:00+01:00"), time: time)
        #expect(monday.key == "week-2026-11-30")
    }

    @Test func weeksAcrossDaylightSavingChanges() {
        let spring = ReportRules.period(.week, containing: iso("2027-03-28T12:00:00+02:00"), time: time)
        #expect(spring.start == iso("2027-03-22T00:00:00+01:00"))
        #expect(spring.end == iso("2027-03-29T00:00:00+02:00"))
        #expect(spring.end.timeIntervalSince(spring.start) == 167 * 3600)
        #expect(ReportRules.dayKeys(in: spring, time: time).count == 7)
        let autumn = ReportRules.period(.week, containing: iso("2026-10-25T12:00:00+01:00"), time: time)
        #expect(autumn.end.timeIntervalSince(autumn.start) == 169 * 3600)
    }

    @Test func monthBoundsAndPreviousMonth() {
        let month = ReportRules.lastCompleted(.month, now: iso("2026-12-01T08:00:00+01:00"), time: time)
        #expect(month.start == iso("2026-11-01T00:00:00+01:00"))
        #expect(month.end == iso("2026-12-01T00:00:00+01:00"))
        #expect(month.key == "month-2026-11")
        #expect(ReportRules.dayKeys(in: month, time: time).count == 30)
        let october = ReportRules.previous(month, time: time)
        #expect(october.start == iso("2026-10-01T00:00:00+02:00"))
        #expect(october.key == "month-2026-10")
        #expect(ReportFormat.title(month, time: time) == "Novembre 2026")
        #expect(ReportFormat.title(ReportRules.previous(ReportRules.period(.week, containing: iso("2026-12-08T10:00:00+01:00"),
                                                                           time: time), time: time), time: time)
                == "Du lundi 30 novembre au dimanche 6 décembre")
    }

    private func week(_ monday: String, energy: Double?, absentHours: Double = 40, lightsMinutes: Double = 0,
                      recipes: [String] = [], timers: Int = 0, fireplace: Int = 0, sites: Int = 0) -> [String: HouseLogDay] {
        var days: [String: HouseLogDay] = [:]
        let start = HouseLogRules.day(fromKey: monday, time: time)!
        for offset in 0..<7 {
            var day = HouseLogDay()
            day.energyKWh = energy
            day.absentSeconds = absentHours / 7 * 3600
            day.presentSeconds = (24 - absentHours / 7) * 3600
            if offset == 0 {
                day.lightsAwaySeconds = lightsMinutes * 60
                day.recipes = recipes
                day.timers = timers
                day.fireplaceSessions = fireplace
                day.siteIncidents = sites
                day.siteDownSeconds = Double(sites) * 25 * 60
            }
            days[HouseLogRules.dayKey(time.startOfDay(start, offsetDays: offset), time: time)] = day
        }
        return days
    }

    @Test func comparisonUsesDailyAverages() {
        var days = week("2026-11-23", energy: 15)
        days.merge(week("2026-11-30", energy: 12)) { $1 }
        // Un jour de consommation manquant ne fausse pas la comparaison.
        days["2026-12-06"]?.energyKWh = nil
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        #expect(report.totals.energyKWh == 72)
        #expect(report.totals.energyDays == 6)
        #expect(report.energyChange.map { Int($0.rounded()) } == -20)
        #expect(report.highlights.first == "Électricité : 72 kWh, 20\u{00A0}% de moins que la semaine précédente.")
    }

    @Test func tooFewEnergyDaysGiveNoComparison() {
        var days = week("2026-11-30", energy: 12)
        days.merge(week("2026-11-23", energy: nil)) { $1 }
        days["2026-11-23"]?.energyKWh = 10
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        #expect(report.energyChange == nil)
        #expect(ReportFormat.change(report.energyChange) == nil)
    }

    @Test func periodsWithTooFewLoggedDaysAreNotCompared() {
        var days = week("2026-11-30", energy: 12, absentHours: 42)
        // Semaine précédente : trois jours notés seulement (iPad éteint), très différente.
        for (key, value) in week("2026-11-23", energy: 20, absentHours: 7) where key <= "2026-11-25" {
            days[key] = value
        }
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        #expect(report.previous.loggedDays == 3)
        #expect(report.energyChange == nil)
        #expect(!report.highlights.contains { $0.contains("contre") || $0.contains("que la semaine précédente") })
        days["2026-11-26"] = week("2026-11-23", energy: 20, absentHours: 7)["2026-11-26"]
        let compared = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        #expect(compared.energyChange != nil)
        #expect(ReportRules.minimumLoggedDays(.month) == 15)
    }

    @Test func highlightsAreRankedAndCappedAtThree() {
        var days = week("2026-11-23", energy: 12, absentHours: 30)
        days.merge(week("2026-11-30", energy: 12.2, absentHours: 45, lightsMinutes: 80,
                        recipes: ["Lasagnes", "Gratin", "Lasagnes"], timers: 4, fireplace: 2, sites: 1)) { $1 }
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        #expect(report.highlights == [
            "Un site est tombé, 25 min d'indisponibilité au total.",
            "Des lampes sont restées allumées 1 h 20 en votre absence.",
            "3 recettes cuisinées, dont Lasagnes, 4 minuteurs.",
        ])
    }

    @Test func calmWeekAndEmptyWeek() {
        let calm = ReportRules.highlights(ReportTotals(calendarDays: 7, loggedDays: 7), previous: ReportTotals(),
                                          energyChange: nil, kind: .week)
        #expect(calm == ["Semaine calme, rien de marquant."])
        let empty = ReportRules.lastReport(.month, log: HouseLog(), now: iso("2026-12-08T10:00:00+01:00"), time: time)
        #expect(empty.isEmpty)
        #expect(empty.highlights.isEmpty)
    }

    @Test func absenceComparisonAndNoForgottenLights() {
        var days = week("2026-11-23", energy: nil, absentHours: 20)
        days.merge(week("2026-11-30", energy: nil, absentHours: 42)) { $1 }
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        #expect(report.highlights.contains("Maison vide 42 h, contre 20 h la semaine précédente."))
    }

    @Test func durations() {
        #expect(ReportFormat.duration(minutes: 25) == "25 min")
        #expect(ReportFormat.duration(minutes: 80) == "1 h 20")
        #expect(ReportFormat.duration(minutes: 180) == "3 h")
        #expect(ReportFormat.hours(41.6) == "42 h")
        #expect(ReportFormat.change(-12.4) == "-12\u{00A0}%")
        #expect(ReportFormat.change(3.6) == "+4\u{00A0}%")
    }

    @Test func depositCarriesTheReportForClaude() throws {
        let days = week("2026-11-30", energy: 12, recipes: ["Lasagnes"])
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        let deposit = ReportDeposit(report, time: time)
        #expect(deposit.day == "2026-12-06")
        #expect(deposit.kind == "report.week")
        let json = try #require(String(data: JSONEncoder().encode(deposit), encoding: .utf8))
        #expect(json.contains("\"source\":\"totem\""))
        #expect(json.contains("\"period\":\"week-2026-11-30\""))
        #expect(try JSONEncoder().encode(deposit.payload).count < 8192)
    }

    @Test func depositedRecipesAreDistinctCountedAndCapped() throws {
        let titles = ["Lasagnes", "Gratin", " Lasagnes ", "Soupe", "Gratin", "Lasagnes"]
            + (1...30).map { "Recette numéro \($0) " + String(repeating: "très longue ", count: 20) }
        let recipes = ReportDeposit.Totals.recipes(titles)
        #expect(recipes.count == ReportDeposit.Totals.maxRecipes)
        #expect(recipes.prefix(3).map(\.title) == ["Lasagnes", "Gratin", "Soupe"])
        #expect(recipes.prefix(3).map(\.count) == [3, 2, 1])
        #expect(recipes.allSatisfy { $0.title.count <= ReportDeposit.Totals.maxTitleLength })

        var days = week("2026-11-30", energy: 12)
        for (index, key) in days.keys.sorted().enumerated() { days[key]?.recipes = Array(titles[(index * 5)..<(index * 5 + 5)]) }
        let report = ReportRules.lastReport(.week, log: HouseLog(days: days), now: iso("2026-12-07T09:00:00+01:00"), time: time)
        let payload = try JSONEncoder().encode(ReportDeposit(report, time: time).payload)
        #expect(payload.count < 8192)
        #expect(String(decoding: payload, as: UTF8.self).contains(#"{"count":3,"title":"Lasagnes"}"#)
                || String(decoding: payload, as: UTF8.self).contains(#"{"title":"Lasagnes","count":3}"#))
    }
}

@MainActor
struct ReportsControllerTests {
    private let time = TimeContext.paris

    private func log() -> HouseLog {
        var days: [String: HouseLogDay] = [:]
        for offset in 0..<40 {
            var day = HouseLogDay()
            day.energyKWh = 12
            day.presentSeconds = 16 * 3600
            days[HouseLogRules.dayKey(time.startOfDay(iso("2026-12-06T12:00:00+01:00"), offsetDays: -offset), time: time)] = day
        }
        return HouseLog(days: days)
    }

    private func controller(_ store: any LocalStore, _ clock: TestClock, _ notifier: any NotifierService,
                            quiet: Bool = false, reports: (any ReportsSupabaseService)? = nil) -> ReportsController {
        ReportsController(store: store, clock: clock, time: time, seedsDemo: false,
                          observe: { HouseObservation(presence: .present) }, notifier: { notifier },
                          reportsService: { reports }, isQuiet: { quiet })
    }

    @Test func weeklyReportIsSentOnceOnMondayMorning() async throws {
        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        let clock = TestClock(iso("2026-12-07T07:30:00+01:00"))
        let notifier = DemoNotifierService()
        let first = controller(store, clock, notifier)
        await first.deliver()
        #expect(notifier.recentMessages.isEmpty)

        clock.set(iso("2026-12-07T08:05:00+01:00"))
        await first.deliver()
        await first.deliver()
        #expect(notifier.recentMessages.map(\.title) == ["Rapport de la semaine"])

        let restarted = controller(store, clock, notifier)
        clock.advance(by: 3600)
        await restarted.deliver()
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func monthlyReportOnTheFirstAndNotTooLate() async throws {
        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        let notifier = DemoNotifierService()
        // Mercredi 2 décembre : la semaine est trop loin, le mois encore dans sa fenêtre.
        let clock = TestClock(iso("2026-12-02T07:00:00+01:00"))
        await controller(store, clock, notifier).deliver()
        #expect(notifier.recentMessages.map(\.title) == ["Rapport de novembre 2026"])
        clock.set(iso("2026-12-03T09:00:00+01:00"))
        await controller(store, clock, notifier).deliver()
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func goodNightAndEmptyLogHoldTheReportBack() async throws {
        let notifier = DemoNotifierService()
        let clock = TestClock(iso("2026-12-07T08:30:00+01:00"))
        await controller(InMemoryLocalStore(), clock, notifier).deliver()
        #expect(notifier.recentMessages.isEmpty)

        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        await controller(store, clock, notifier, quiet: true).deliver()
        #expect(notifier.recentMessages.isEmpty)
        await controller(store, clock, notifier).deliver()
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func failedSendIsRetried() async throws {
        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        let clock = TestClock(iso("2026-12-07T08:30:00+01:00"))
        let notifier = OfflineNotifier()
        let reports = controller(store, clock, notifier)
        await reports.deliver()
        #expect(notifier.sent.isEmpty)
        notifier.isOffline = false
        // Pas de nouvel essai à chaque minute : 15 min après le premier échec.
        clock.advance(by: 14 * 60)
        await reports.deliver()
        #expect(notifier.sent.isEmpty)
        clock.advance(by: 60)
        await reports.deliver()
        await reports.deliver()
        #expect(notifier.sent.map(\.title) == ["Rapport de la semaine"])
    }

    @Test func repeatedFailuresWaitAnHourAndSurviveARestart() async throws {
        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        let clock = TestClock(iso("2026-12-07T08:30:00+01:00"))
        let notifier = OfflineNotifier()
        await controller(store, clock, notifier).deliver()
        clock.advance(by: 15 * 60)
        await controller(store, clock, notifier).deliver()
        notifier.isOffline = false
        clock.advance(by: 30 * 60)
        await controller(store, clock, notifier).deliver()
        #expect(notifier.sent.isEmpty)
        clock.advance(by: 30 * 60)
        await controller(store, clock, notifier).deliver()
        #expect(notifier.sent.count == 1)
        let ledger = try #require(store.load(ReportLedger.self, key: ReportsController.ledgerKey))
        #expect(ledger.failures.isEmpty)
    }

    @Test func failedDepositIsSpacedToo() async throws {
        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        let clock = TestClock(iso("2026-12-07T08:30:00+01:00"))
        let depot = RecordingReports()
        depot.canDeposit = true
        depot.isFailing = true
        let reports = controller(store, clock, DemoNotifierService(), reports: depot)
        await reports.deliver()
        await reports.deliver()
        #expect(depot.attempts == 2)
        depot.isFailing = false
        clock.advance(by: 15 * 60)
        await reports.deliver()
        #expect(depot.deposits.map(\.kind) == ["report.week", "report.month"])
    }

    @Test func demoServicesDoNotWriteIntoTheRealLog() {
        let services = AppServices(environment: .preview())
        let real = HouseObservation.current(services, includesDemo: false)
        #expect(real.presence == .unknown)
        #expect(real.lightsOn == nil)
        #expect(real.energyDays.isEmpty)
        #expect(real.downSiteIds.isEmpty)
        let demo = HouseObservation.current(services, includesDemo: true)
        #expect(demo.energyDays == HouseLogRules.energyDays(from: services.energy.summary))
    }

    @Test func reportIsDepositedOnceWhenSupabaseIsReady() async throws {
        let store = InMemoryLocalStore()
        try store.save(log(), key: ReportsController.logKey)
        let clock = TestClock(iso("2026-12-07T08:30:00+01:00"))
        let depot = RecordingReports()
        let reports = controller(store, clock, DemoNotifierService(), reports: depot)
        await reports.deliver()
        #expect(depot.deposits.isEmpty)
        depot.canDeposit = true
        await reports.deliver()
        await reports.deliver()
        // Le mois de novembre est encore dans sa semaine de dépôt.
        #expect(depot.deposits.map(\.kind) == ["report.week", "report.month"])
    }

    @Test func samplingFillsTheLogAndSavesIt() throws {
        let store = InMemoryLocalStore()
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let reports = controller(store, clock, DemoNotifierService())
        reports.sample()
        clock.advance(by: 60)
        reports.sample()
        #expect(reports.log.days["2026-12-08"]?.presentSeconds == 60)
        #expect(store.load(HouseLog.self, key: ReportsController.logKey) != nil)
    }

    @Test func demoSeedGivesAWeekAndAMonthToShow() {
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let reports = ReportsController(store: InMemoryLocalStore(), clock: clock, time: time, seedsDemo: true,
                                        observe: { HouseObservation() }, notifier: { DemoNotifierService() })
        let week = reports.report(.week, now: clock.now)
        #expect(week.totals.loggedDays == 7)
        #expect(week.energyChange != nil)
        #expect((2...3).contains(week.highlights.count))
        #expect(!reports.report(.month, now: clock.now).isEmpty)
    }
}

@MainActor
private final class OfflineNotifier: NotifierService {
    let mode = ServiceMode.live
    let health = ServiceHealth.ok
    var isOffline = true
    private(set) var sent: [PushMessage] = []
    var recentMessages: [PushMessage] { sent }

    func send(_ message: PushMessage) async throws {
        if isOffline { throw HTTPError.offline }
        sent.append(message)
    }

    func reloadConfiguration() {}
}

@MainActor
private final class RecordingReports: ReportsSupabaseService {
    let mode = ServiceMode.live
    let health = ServiceHealth.ok
    var canDeposit = false
    var isFailing = false
    let mailDigests: [MailDigest] = []
    private(set) var deposits: [ReportDeposit] = []
    private(set) var attempts = 0

    func start() async {}
    func stop() {}
    func refresh() async {}
    func setStatus(_ id: MailDigest.ID, _ status: MailDigestStatus) async throws {}
    func deposit(_ deposit: ReportDeposit) async throws {
        attempts += 1
        if isFailing { throw HTTPError.offline }
        deposits.append(deposit)
    }
}

struct MailDigestTests {
    private let time = TimeContext.paris

    private func decode(_ json: String) throws -> [MailDigest] {
        try SupabaseRowDecoding.decodeList(MailDigestRow.self, from: Data(json.utf8), table: "mail_digests")
            .map { $0.model(time: time) }
    }

    @Test func tolerantDecoding() throws {
        let digests = try decode("""
        [
          {"id": "6F1C2E40-0000-4000-8000-000000000001", "sender": "impots.gouv <ne-pas-repondre@dgfip.finances.gouv.fr>",
           "subject": " Taxe foncière ", "summary": "Avis disponible.", "action": "Payer", "due_on": "2026-12-15",
           "status": "todo", "message_id": "abc", "received_at": "2026-12-07T08:00:00.123456+00:00",
           "created_at": "2026-12-07T09:00:00+00:00", "updated_at": "2026-12-07T09:00:00+00:00", "extra": 1},
          {"id": "6F1C2E40-0000-4000-8000-000000000002", "sender": null, "subject": "Devis", "summary": null,
           "action": "", "due_on": "pas une date", "created_at": "2026-12-08T09:00:00+00:00"},
          {"id": "6F1C2E40-0000-4000-8000-000000000003", "sender": "x", "subject": "", "summary": "  "},
          {"id": "6F1C2E40-0000-4000-8000-000000000004", "sender": "x", "subject": "Archivé", "status": "archived"},
          {"id": "pas un uuid", "subject": "x"},
          {"id": "6F1C2E40-0000-4000-8000-000000000005", "sender": "x", "subject": "Fait", "status": "DONE",
           "due_on": "2026-12-20T10:00:00+01:00"}
        ]
        """)
        #expect(digests.count == 3)
        let first = digests[0]
        #expect(first.subject == "Taxe foncière")
        #expect(first.dueOn == iso("2026-12-15T00:00:00+01:00"))
        #expect(first.receivedAt == iso("2026-12-07T08:00:00.123Z"))
        #expect(MailDigestRules.senderName(first.sender) == "impots.gouv")
        let second = digests[1]
        #expect(second.status == .todo)
        #expect(second.action == nil)
        #expect(second.dueOn == nil)
        #expect(MailDigestRules.senderName(second.sender) == "Expéditeur inconnu")
        #expect(digests[2].status == .done)
        #expect(digests[2].dueOn == iso("2026-12-20T00:00:00+01:00"))
    }

    @Test func pendingAreSortedByDueDateThenNewest() {
        func digest(_ n: Int, due: String?, created: String, status: MailDigestStatus = .todo) -> MailDigest {
            MailDigest(id: UUID(), sender: "s", subject: "\(n)", summary: "", action: nil,
                       dueOn: due.map { iso($0) }, status: status, receivedAt: nil, createdAt: iso(created))
        }
        let sorted = MailDigestRules.pending([
            digest(1, due: nil, created: "2026-12-08T10:00:00Z"),
            digest(2, due: "2026-12-20T00:00:00+01:00", created: "2026-12-01T10:00:00Z"),
            digest(3, due: "2026-12-10T00:00:00+01:00", created: "2026-12-02T10:00:00Z"),
            digest(4, due: nil, created: "2026-12-09T10:00:00Z"),
            digest(5, due: "2026-12-09T00:00:00+01:00", created: "2026-12-02T10:00:00Z", status: .ignored),
        ])
        #expect(sorted.map(\.subject) == ["3", "2", "4", "1"])
    }

    @Test func senderAndDueLabels() {
        #expect(MailDigestRules.senderName("\"Camille Roux\" <camille@example.fr>") == "Camille Roux")
        #expect(MailDigestRules.senderName("<camille@example.fr>") == "camille@example.fr")
        #expect(MailDigestRules.senderName("SNCF Connect") == "SNCF Connect")
        let now = iso("2026-12-08T10:00:00+01:00")
        #expect(MailDigestRules.dueLabel(iso("2026-12-07T00:00:00+01:00"), now: now, time: time) == "En retard")
        #expect(MailDigestRules.dueLabel(iso("2026-12-09T00:00:00+01:00"), now: now, time: time) == "Demain")
        #expect(MailDigestRules.dueLabel(iso("2026-12-12T00:00:00+01:00"), now: now, time: time) == "Dans 4 jours")
        #expect(MailDigestRules.dueLabel(iso("2026-12-28T00:00:00+01:00"), now: now, time: time) == "Le 28 décembre")
        #expect(MailDigestRules.isUrgent(iso("2026-12-09T00:00:00+01:00"), now: now, time: time))
    }

    @MainActor
    @Test func demoMarksDoneAndIgnored() async throws {
        let demo = DemoReportsSupabaseService(clock: TestClock(iso("2026-12-08T10:00:00+01:00")), time: time)
        #expect(MailDigestRules.pending(demo.mailDigests).count == 3)
        let first = demo.mailDigests[0].id
        try await demo.setStatus(first, .done)
        try await demo.setStatus(demo.mailDigests[1].id, .ignored)
        #expect(MailDigestRules.pending(demo.mailDigests).count == 1)
    }

    @Test func migrationKeepsTheSecurityModel() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("supabase/migrations/0005_rapports.sql")
        let sql = try String(contentsOf: url, encoding: .utf8)
        #expect(sql.contains("alter table public.mail_digests enable row level security"))
        #expect(sql.contains("using ((select private.is_member())) with check ((select private.is_member()))"))
        #expect(sql.contains("revoke all on public.mail_digests from anon, authenticated"))
        #expect(sql.contains("set search_path = ''"))
        #expect(sql.contains("revoke execute on function private.mail_digests_before_insert() from public, anon, authenticated"))
        #expect(!sql.contains("drop table") && !sql.contains("drop policy") && !sql.contains("drop constraint"))
        #expect(!sql.contains("device_tokens"))
        #expect(!sql.contains("security definer"))
        #expect(SupabaseRealtime.channels.contains(RealtimeChannelPlan(name: "totem-rapports", tables: ["mail_digests"])))
    }
}
