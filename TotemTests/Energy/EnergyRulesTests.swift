import Foundation
import Testing
@testable import Totem

private let paris = TimeContext.paris

private func decode(_ json: String) throws -> ConsoMeasureResponse {
    try JSONDecoder().decode(ConsoMeasureResponse.self, from: Data(json.utf8))
}

private func curveDays(_ json: String) throws -> [EnergyDay] {
    EnergyDayBuilder.days(from: ConsoAPIParser.loadCurve(try decode(json), time: paris), time: paris)
}

struct ConsoDecodingTests {
    @Test func recordedLoadCurveGivesOneFullDay() throws {
        let samples = ConsoAPIParser.loadCurve(try decode(ConsoFixtures.loadCurveApril1), time: paris)
        #expect(samples.count == 48)
        #expect(samples.first?.start == iso("2026-04-01T00:00:00+02:00"))
        #expect(samples.first?.end == iso("2026-04-01T00:30:00+02:00"))
        #expect(samples.first?.watts == 110)
        #expect(samples.last?.end == iso("2026-04-02T00:00:00+02:00"))

        let days = EnergyDayBuilder.days(from: samples, time: paris)
        #expect(days.count == 1)
        let day = try #require(days.first)
        #expect(day.date == iso("2026-04-01T00:00:00+02:00"))
        #expect(day.points.count == 48)
        #expect(day.expectedSlots == 48)
        #expect(day.missingSlots == 0)
        #expect(day.isComplete)
        #expect(day.hasCurve)
        #expect(day.maxPowerW == 2720)
        #expect(day.maxPowerAt == iso("2026-04-01T04:00:00+02:00"))
    }

    /// Même jour, deux routes enregistrées : la courbe de charge retrouve le total d'Enedis au Wh près.
    @Test func loadCurveTotalMatchesRecordedDailyConsumption() throws {
        let curve = try #require(try curveDays(ConsoFixtures.loadCurveApril1).first)
        let daily = ConsoAPIParser.daily(try decode(ConsoFixtures.dailyApril1To3), time: paris)
        #expect(daily.count == 3)
        #expect(daily[0].day == iso("2026-04-01T00:00:00+02:00"))
        #expect(abs(daily[0].kWh - 9.271) < 1e-9)
        #expect(abs(curve.totalKWh - daily[0].kWh) < 1e-9)
        #expect(abs(daily[2].kWh - 14.054) < 1e-9)
    }

    @Test func dailyValuesBecomeTotalsOnlyDays() throws {
        let days = EnergyDayBuilder.days(from: ConsoAPIParser.daily(try decode(ConsoFixtures.dailyApril1To3), time: paris), time: paris)
        #expect(days.map(\.totalKWh) == [9.271, 12.724, 14.054])
        #expect(days.allSatisfy { !$0.hasCurve && $0.points.isEmpty && $0.isComplete && $0.maxPowerW == nil })
    }

    @Test func nullAndNumericValues() throws {
        let json = #"{"grandeur":[{"unite":"W","points":[{"v":null,"d":"2026-12-06 00:30:00","p":"PT30M"},{"v":250,"d":"2026-12-06 01:00:00","p":"PT30M"}]}]}"#
        let samples = ConsoAPIParser.loadCurve(try decode(json), time: paris)
        #expect(samples.map(\.watts) == [nil, 250])
    }

    @Test func missingFieldsAreTolerated() throws {
        #expect(try decode("{}").grandeur.isEmpty)
        #expect(try decode(#"{"grandeur":[{"unite":"W"}]}"#).consumption?.points.isEmpty == true)
    }

    @Test func errorBodies() throws {
        let enedis = try JSONDecoder().decode(ConsoErrorBody.self, from: Data(ConsoFixtures.invertedDates.utf8))
        #expect(enedis.status == 400)
        #expect(enedis.code == "ADAM-ERR0002")
        #expect(enedis.detail == "La date de fin doit être supérieure à la date de début.")
        let auth = try JSONDecoder().decode(ConsoErrorBody.self, from: Data(ConsoFixtures.unauthorized.utf8))
        #expect(auth.status == 401)
        #expect(auth.detail == nil)
        #expect(auth.message?.hasPrefix("Votre token est invalide") == true)
    }

    @Test func durations() {
        #expect(ConsoAPIParser.durationSeconds("PT30M") == 1800)
        #expect(ConsoAPIParser.durationSeconds("PT10M") == 600)
        #expect(ConsoAPIParser.durationSeconds("PT1H") == 3600)
        #expect(ConsoAPIParser.durationSeconds("PT1H30M") == 5400)
        #expect(ConsoAPIParser.durationSeconds("P1D") == nil)
        #expect(ConsoAPIParser.durationSeconds("PT") == nil)
        #expect(ConsoAPIParser.durationSeconds(nil) == nil)
    }

    @Test func localTimestamps() {
        #expect(ConsoAPIParser.localDateTime("2026-12-06 19:30:00", time: paris) == iso("2026-12-06T19:30:00+01:00"))
        #expect(ConsoAPIParser.localDateTime("2026-07-06T19:30:00", time: paris) == iso("2026-07-06T19:30:00+02:00"))
        #expect(ConsoAPIParser.localDateTime("2026-12-06 24:00:00", time: paris) == iso("2026-12-07T00:00:00+01:00"))
        #expect(ConsoAPIParser.localDateTime("2026-12-06T19:30:00+00:00", time: paris) == iso("2026-12-06T20:30:00+01:00"))
        #expect(ConsoAPIParser.localDateTime("pas une date", time: paris) == nil)
        #expect(ConsoAPIParser.queryDay(iso("2026-12-06T23:30:00+01:00"), time: paris) == "2026-12-06")
        #expect(ConsoAPIParser.queryDay(iso("2026-12-06T23:30:00Z"), time: paris) == "2026-12-07")
    }
}

struct EnergyDayBuilderTests {
    @Test func weekWindowIsSplitByCivilDay() throws {
        let days = ["2026-11-30", "2026-12-01", "2026-12-02"]
        let json = ConsoFixtures.loadCurve(labels: ConsoFixtures.labels(days: days)) { _ in 1000 }
        let built = try curveDays(json)
        #expect(built.map(\.date) == [
            iso("2026-11-30T00:00:00+01:00"), iso("2026-12-01T00:00:00+01:00"), iso("2026-12-02T00:00:00+01:00"),
        ])
        // Le point de 00:00 du lendemain ferme la dernière demi-heure de la veille.
        #expect(built.allSatisfy { $0.points.count == 48 && $0.isComplete && abs($0.totalKWh - 24) < 1e-9 })
    }

    @Test func springForwardDayHasFortySixSlots() throws {
        var labels = ["2026-03-29 00:30:00", "2026-03-29 01:00:00", "2026-03-29 01:30:00"]
        for minutes in stride(from: 180, through: 1410, by: 30) {
            labels.append("2026-03-29 \(String(format: "%02d:%02d", minutes / 60, minutes % 60)):00")
        }
        labels.append("2026-03-30 00:00:00")
        #expect(labels.count == 46)
        let day = try #require(try curveDays(ConsoFixtures.loadCurve(labels: labels) { _ in 2000 }).first)
        #expect(day.expectedSlots == 46)
        #expect(day.points.count == 46)
        #expect(day.isComplete)
        #expect(abs(day.totalKWh - 46) < 1e-9)
    }

    @Test func fallBackDayHasFiftySlots() throws {
        var labels = ["2026-10-25 00:30:00", "2026-10-25 01:00:00", "2026-10-25 01:30:00", "2026-10-25 02:00:00",
                      "2026-10-25 02:30:00", "2026-10-25 02:00:00", "2026-10-25 02:30:00"]
        for minutes in stride(from: 180, through: 1410, by: 30) {
            labels.append("2026-10-25 \(String(format: "%02d:%02d", minutes / 60, minutes % 60)):00")
        }
        labels.append("2026-10-26 00:00:00")
        #expect(labels.count == 50)
        let day = try #require(try curveDays(ConsoFixtures.loadCurve(labels: labels) { $0 == 5 ? 4000 : 1000 }).first)
        #expect(day.expectedSlots == 50)
        #expect(day.points.count == 50)
        #expect(day.missingSlots == 0)
        #expect(abs(day.totalKWh - (49 * 0.5 + 2)) < 1e-9)
        // « 02:00 » vu une seconde fois est une fin d'intervalle : il ferme la dernière demi-heure d'été.
        #expect(day.maxPowerAt == iso("2026-10-25T02:30:00+02:00"))
        #expect(zip(day.points, day.points.dropFirst()).allSatisfy { $1.start.timeIntervalSince($0.start) == 1800 })
    }

    @Test func missingHalfHoursAreFlaggedNotInvented() throws {
        let labels = ConsoFixtures.labels(days: ["2026-12-06"])
        let json = ConsoFixtures.loadCurve(labels: labels) { index in [10, 11, 30].contains(index) ? nil : 1000 }
        let day = try #require(try curveDays(json).first)
        #expect(day.points.count == 45)
        #expect(day.missingSlots == 3)
        #expect(!day.isComplete)
        #expect(abs(day.totalKWh - 22.5) < 1e-9)
    }

    @Test func truncatedDayIsIncomplete() throws {
        let labels = Array(ConsoFixtures.labels(days: ["2026-12-06"]).prefix(40))
        let day = try #require(try curveDays(ConsoFixtures.loadCurve(labels: labels) { _ in 500 }).first)
        #expect(day.missingSlots == 8)
    }

    @Test func dayWithoutAnyValueIsNotPublished() throws {
        let labels = ConsoFixtures.labels(days: ["2026-12-05", "2026-12-06"])
        let json = ConsoFixtures.loadCurve(labels: labels) { $0 < 48 ? 700 : nil }
        #expect(try curveDays(json).map(\.date) == [iso("2026-12-05T00:00:00+01:00")])
    }

    @Test func tenMinuteStepsAreAveragedPerHalfHour() {
        let start = iso("2026-12-06T10:00:00+01:00")
        let samples = [600.0, 900, 1200].enumerated().map { index, watts in
            PowerSample(start: start.addingTimeInterval(Double(index) * 600),
                        end: start.addingTimeInterval(Double(index + 1) * 600), watts: watts)
        }
        let day = EnergyDayBuilder.days(from: samples, time: paris).first
        #expect(day?.points == [EnergyPoint(start: start, watts: 900)])
        #expect(day?.missingSlots == 47)
    }

    @Test func hourlyStepIsSplitAndPartialCoverageIsMissing() {
        let start = iso("2026-12-06T10:00:00+01:00")
        let samples = [
            PowerSample(start: start, end: start.addingTimeInterval(3600), watts: 800),
            PowerSample(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(4200), watts: 800),
        ]
        let day = EnergyDayBuilder.days(from: samples, time: paris).first
        #expect(day?.points.map(\.watts) == [800, 800])
        #expect(abs((day?.totalKWh ?? 0) - 0.8) < 1e-9)
    }
}

struct EnergySummaryTests {
    private func day(_ text: String, kWh: Double, missing: Int = 0) -> EnergyDay {
        EnergyDay(date: iso(text), points: [], totalKWh: kWh, maxPowerW: nil, maxPowerAt: nil, missingSlots: missing)
    }

    @Test func latestDayBeforeTodayIsComparedWithTheWeekBefore() throws {
        let days = [
            day("2026-11-29T00:00:00+01:00", kWh: 10),
            day("2026-12-05T00:00:00+01:00", kWh: 9),
            day("2026-12-06T00:00:00+01:00", kWh: 9.2),
        ]
        let summary = try #require(EnergySummaryBuilder.summary(
            days: days, now: iso("2026-12-07T09:00:00+01:00"), pricePerKWh: 0.2, time: paris))
        #expect(summary.day.date == iso("2026-12-06T00:00:00+01:00"))
        #expect(summary.reference?.totalKWh == 10)
        #expect(abs((summary.deltaKWh ?? 0) + 0.8) < 1e-9)
        #expect(abs((summary.deltaPercent ?? 0) + 8) < 1e-9)
        #expect(abs(summary.cost - 1.84) < 1e-9)
        #expect(summary.isComparable)
    }

    @Test func todayIsNeverTheSummaryAndAMissingReferenceIsNil() throws {
        let days = [day("2026-12-05T00:00:00+01:00", kWh: 9), day("2026-12-07T00:00:00+01:00", kWh: 2)]
        let summary = try #require(EnergySummaryBuilder.summary(
            days: days, now: iso("2026-12-07T09:00:00+01:00"), pricePerKWh: 0.2, time: paris))
        #expect(summary.day.date == iso("2026-12-05T00:00:00+01:00"))
        #expect(summary.reference == nil)
        #expect(summary.deltaPercent == nil)
        #expect(!summary.isComparable)
        #expect(EnergySummaryBuilder.summary(days: [], now: .now, pricePerKWh: 0.2, time: paris) == nil)
    }

    @Test func referenceAcrossTheClockChange() throws {
        let days = [day("2026-10-21T00:00:00+02:00", kWh: 8), day("2026-10-28T00:00:00+01:00", kWh: 8, missing: 2)]
        let summary = try #require(EnergySummaryBuilder.summary(
            days: days, now: iso("2026-10-29T09:00:00+01:00"), pricePerKWh: 0.2, time: paris))
        #expect(summary.reference?.date == iso("2026-10-21T00:00:00+02:00"))
        #expect(!summary.isComparable)
    }
}

struct EnergyInputAndFormatTests {
    @Test func prmValidation() {
        #expect(EnergyInput.normalizedPRM("12345678901234") == "12345678901234")
        #expect(EnergyInput.normalizedPRM(" 1234 5678 9012 34 ") == "12345678901234")
        #expect(EnergyInput.normalizedPRM("1234567890123") == nil)
        #expect(EnergyInput.normalizedPRM("123456789012345") == nil)
        #expect(EnergyInput.normalizedPRM("1234567890123A") == nil)
        #expect(EnergyInput.normalizedPRM("١٢٣٤٥٦٧٨٩٠١٢٣٤") == nil)
        #expect(EnergyInput.normalizedPRM("") == nil)
    }

    @Test func priceParsing() {
        #expect(EnergyInput.price("0,2016") == 0.2016)
        #expect(EnergyInput.price("0.25 €") == 0.25)
        #expect(EnergyInput.price("0") == nil)
        #expect(EnergyInput.price("12") == nil)
        #expect(EnergyInput.price("abc") == nil)
    }

    @Test func texts() {
        let format = EnergyFormat(time: paris)
        #expect(format.kWh(12.44) == "12,4\u{00A0}kWh")
        #expect(format.euros(2.5) == "2,50\u{00A0}€")
        #expect(format.power(850.4) == "850\u{00A0}W")
        #expect(format.power(3240) == "3,2\u{00A0}kW")
        #expect(format.signedPercent(-8.4) == "\u{2212}8\u{00A0}%")
        #expect(format.signedPercent(12.5) == "+13\u{00A0}%")
        #expect(format.signedPercent(0.3) == "0\u{00A0}%")
        #expect(format.signedKWh(-0.84) == "\u{2212}0,8\u{00A0}kWh")
        #expect(format.signedKWh(0.01) == "0,0\u{00A0}kWh")
        #expect(format.slot(iso("2026-12-06T19:30:00+01:00")) == "19:30 à 20:00")
        #expect(format.missing(1) == "1 demi-heure manquante")
        #expect(format.missing(3) == "3 demi-heures manquantes")
        #expect(format.dayLabel(iso("2026-12-06T00:00:00+01:00"), now: iso("2026-12-07T09:00:00+01:00")) == "Hier")
    }

    @Test func comparisonCaptions() {
        let format = EnergyFormat(time: paris)
        let firstOfMonth = iso("2026-12-01T00:00:00+01:00")
        #expect(format.referenceDay(firstOfMonth) == "mardi 1er")
        #expect(format.referenceDay(iso("2026-11-29T00:00:00+01:00")) == "dimanche 29")
        #expect(format.gapText(-11.2, reference: firstOfMonth) == "\u{2212}11\u{00A0}% par rapport au mardi 1er")
        #expect(format.gapText(7.6, reference: firstOfMonth) == "+8\u{00A0}% par rapport au mardi 1er")
        #expect(format.gapText(0.3, reference: firstOfMonth) == "0\u{00A0}% par rapport au mardi 1er")
        #expect(format.deltaText(-1.46, dayLabel: "Hier") == "Hier : 1,5\u{00A0}kWh de moins")
        #expect(format.deltaText(0.8, dayLabel: "Hier") == "Hier : 0,8\u{00A0}kWh de plus")
        #expect(format.deltaText(0.01, dayLabel: "Hier") == "Hier : autant")
    }

    @Test func comparisonSentence() {
        let format = EnergyFormat(time: paris)
        let day = EnergyDay(date: iso("2026-12-06T00:00:00+01:00"), points: [], totalKWh: 9.2, maxPowerW: nil, maxPowerAt: nil)
        let reference = EnergyDay(date: iso("2026-11-29T00:00:00+01:00"), points: [], totalKWh: 10, maxPowerW: nil, maxPowerAt: nil)
        let summary = EnergySummary(day: day, reference: reference, pricePerKWh: 0.2)
        #expect(format.comparisonSentence(summary) == "8 % de moins que dimanche 29 novembre")
        #expect(format.comparisonSentence(EnergySummary(day: day, reference: nil, pricePerKWh: 0.2)) == nil)
    }

    @Test func cachedDayWithoutNewFieldsStillDecodes() throws {
        let json = #"{"date":"2026-12-06T00:00:00Z","points":[],"totalKWh":4.5}"#
        let day = try JSONCoding.decoder.decode(EnergyDay.self, from: Data(json.utf8))
        #expect(day.totalKWh == 4.5)
        #expect(day.expectedSlots == 48)
        #expect(day.hasCurve)
        #expect(day.isComplete)
    }
}

struct EnergyFetchPlannerTests {
    let today = iso("2026-12-07T00:00:00+01:00")
    let yesterday = iso("2026-12-06T00:00:00+01:00")
    let reference = iso("2026-11-29T00:00:00+01:00")

    private func cache(_ dates: [Date], missing: Int = 0) -> EnergyCache {
        var cache = EnergyCache(prm: "12345678901234")
        cache.days = dates.map {
            EnergyDay(date: $0, points: [], totalKWh: 5, maxPowerW: nil, maxPowerAt: nil, missingSlots: $0 == yesterday ? missing : 0)
        }
        return cache
    }

    private func ledger(requests: Int = 0, attempts: Int = 0, lastAttempt: Date? = nil) -> EnergyRequestLedger {
        var ledger = EnergyRequestLedger()
        ledger.roll(today: today, fingerprint: "abc")
        ledger.requests = requests
        ledger.attempts = attempts
        ledger.lastAttemptAt = lastAttempt
        return ledger
    }

    private func decide(_ now: String, _ cache: EnergyCache, _ ledger: EnergyRequestLedger) -> EnergyFetchDecision {
        EnergyFetchPlanner.decide(now: iso(now), cache: cache, ledger: ledger, jitterMinutes: 17, time: paris)
    }

    private var window: EnergyFetchRequest {
        EnergyFetchRequest(route: .loadCurve, start: iso("2026-11-30T00:00:00+01:00"), end: today)
    }

    private var referenceRequest: EnergyFetchRequest {
        EnergyFetchRequest(route: .loadCurve, start: reference, end: iso("2026-11-30T00:00:00+01:00"), isReference: true)
    }

    @Test func waitsForPublicationTimeWithJitter() {
        #expect(decide("2026-12-07T07:30:00+01:00", cache([reference, iso("2026-12-05T00:00:00+01:00")]), ledger())
            == .wait(until: iso("2026-12-07T08:17:00+01:00"), reason: .notYetPublished))
    }

    @Test func firstLaunchAtNightWaitsForPublicationToo() {
        #expect(decide("2026-12-07T02:00:00+01:00", EnergyCache(), ledger())
            == .wait(until: iso("2026-12-07T08:17:00+01:00"), reason: .notYetPublished))
    }

    @Test func morningAttemptAsksForTheWeekAndTheReference() {
        #expect(decide("2026-12-07T08:20:00+01:00", cache([]), ledger()) == .fetch([window, referenceRequest], countsAsAttempt: true))
        #expect(decide("2026-12-07T08:20:00+01:00", cache([reference]), ledger()) == .fetch([window], countsAsAttempt: true))
    }

    @Test func secondAttemptWaitsForTheAfternoonAndThreeHours() {
        let morning = ledger(requests: 1, attempts: 1, lastAttempt: iso("2026-12-07T08:20:00+01:00"))
        #expect(decide("2026-12-07T09:00:00+01:00", cache([reference]), morning)
            == .wait(until: iso("2026-12-07T13:17:00+01:00"), reason: .notYetPublished))
        #expect(decide("2026-12-07T13:20:00+01:00", cache([reference]), morning) == .fetch([window], countsAsAttempt: true))

        let late = ledger(requests: 1, attempts: 1, lastAttempt: iso("2026-12-07T15:00:00+01:00"))
        #expect(decide("2026-12-07T15:01:00+01:00", cache([reference]), late)
            == .wait(until: iso("2026-12-07T18:00:00+01:00"), reason: .notYetPublished))

        let evening = ledger(requests: 1, attempts: 1, lastAttempt: iso("2026-12-07T18:30:00+01:00"))
        #expect(decide("2026-12-07T18:31:00+01:00", cache([reference]), evening)
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .notYetPublished))
    }

    @Test func givesUpUntilTomorrowAfterTwoAttempts() {
        #expect(decide("2026-12-07T16:00:00+01:00", cache([reference]), ledger(requests: 2, attempts: 2))
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .notYetPublished))
    }

    @Test func upToDateWaitsForTomorrow() {
        #expect(decide("2026-12-07T09:00:00+01:00", cache([reference, yesterday]), ledger(requests: 1, attempts: 1))
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .upToDate))
    }

    @Test func incompleteYesterdayIsRetried() {
        #expect(decide("2026-12-07T09:00:00+01:00", cache([reference, yesterday], missing: 4), ledger())
            == .fetch([window], countsAsAttempt: true))
    }

    @Test func onlyTheReferenceIsAskedOnce() {
        let dayAfterReference = iso("2026-11-30T00:00:00+01:00")
        #expect(decide("2026-12-07T09:00:00+01:00", cache([dayAfterReference, yesterday]), ledger(requests: 1))
            == .fetch([referenceRequest], countsAsAttempt: false))
        var tried = ledger(requests: 2)
        tried.referenceTried = true
        #expect(decide("2026-12-07T09:00:00+01:00", cache([dayAfterReference, yesterday]), tried)
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .upToDate))
    }

    /// Le jour suivant la comparaison est inconnu : la comparaison précède la première donnée.
    @Test func referenceBeforeTheFirstKnownDayIsNotAsked() {
        #expect(decide("2026-12-07T09:00:00+01:00", cache([yesterday]), ledger(requests: 1))
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .upToDate))
    }

    @Test func withoutAnyDataOneDailyProbePerMorning() {
        var empty = EnergyCache(prm: "12345678901234")
        empty.noDataSince = iso("2026-12-06T09:00:00+01:00")
        let probe = EnergyFetchRequest(route: .daily, start: reference, end: today)
        #expect(decide("2026-12-07T07:00:00+01:00", empty, ledger())
            == .wait(until: iso("2026-12-07T08:17:00+01:00"), reason: .noData))
        #expect(decide("2026-12-07T09:00:00+01:00", empty, ledger()) == .fetch([probe], countsAsAttempt: true))
        #expect(decide("2026-12-07T15:00:00+01:00", empty, ledger(requests: 1, attempts: 1))
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .noData))
    }

    @Test func blockedAddressWaitsSevenDaysOrANewConfiguration() {
        var blocked = ledger(requests: 1)
        let until = iso("2026-12-14T09:00:00+01:00")
        blocked.blockedUntil = until
        #expect(decide("2026-12-07T09:30:00+01:00", cache([]), blocked) == .wait(until: until, reason: .blocked(until: until)))
        blocked.roll(today: iso("2026-12-08T00:00:00+01:00"), fingerprint: "abc")
        #expect(blocked.blockedUntil == until)
        blocked.roll(today: iso("2026-12-08T00:00:00+01:00"), fingerprint: "nouveau")
        #expect(blocked.blockedUntil == nil)
    }

    @Test func dailyCapAndHaltStopEverything() {
        #expect(decide("2026-12-07T09:00:00+01:00", cache([]), ledger(requests: EnergyFetchPolicy.dailyRequestCap))
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .dailyLimit))
        var halted = ledger()
        halted.halted = "Jeton refusé."
        #expect(decide("2026-12-07T09:00:00+01:00", cache([]), halted)
            == .wait(until: iso("2026-12-08T08:17:00+01:00"), reason: .halted("Jeton refusé.")))
    }

    @Test func withoutLoadCurveOneDailyCallCoversBothDays() {
        var fallback = cache([])
        fallback.curveUnavailableSince = iso("2026-12-03T09:00:00+01:00")
        #expect(decide("2026-12-07T09:00:00+01:00", fallback, ledger())
            == .fetch([EnergyFetchRequest(route: .daily, start: reference, end: today)], countsAsAttempt: true))
        fallback.curveUnavailableSince = iso("2026-11-29T09:00:00+01:00")
        #expect(decide("2026-12-07T09:00:00+01:00", fallback, ledger()) == .fetch([window, referenceRequest], countsAsAttempt: true))
    }

    @Test func ledgerRollsWithTheDayAndTheConfiguration() {
        var ledger = ledger(requests: 3, attempts: 2)
        ledger.halted = "Jeton refusé."
        ledger.referenceTried = true
        ledger.roll(today: today, fingerprint: "def")
        #expect(ledger.requests == 3)
        #expect(ledger.attempts == 0)
        #expect(ledger.halted == nil)
        #expect(!ledger.referenceTried)
        ledger.attempts = 1
        ledger.roll(today: iso("2026-12-06T00:00:00+01:00"), fingerprint: "def")
        #expect(ledger.requests == 3)
        #expect(ledger.attempts == 1)
        #expect(ledger.day == today)
        ledger.roll(today: iso("2026-12-08T00:00:00+01:00"), fingerprint: "def")
        #expect(ledger.requests == 0)
        #expect(ledger.attempts == 0)
    }

    @Test func cacheMergeKeepsTheMostCompleteDay() {
        var cache = EnergyCache(prm: "12345678901234")
        let full = EnergyDay(date: yesterday, points: [], totalKWh: 10, maxPowerW: nil, maxPowerAt: nil)
        let partial = EnergyDay(date: yesterday, points: [], totalKWh: 6, maxPowerW: nil, maxPowerAt: nil, missingSlots: 10)
        let totalOnly = EnergyDay(date: yesterday, points: [], totalKWh: 11, maxPowerW: nil, maxPowerAt: nil, hasCurve: false)
        let old = EnergyDay(date: iso("2026-11-01T00:00:00+01:00"), points: [], totalKWh: 1, maxPowerW: nil, maxPowerAt: nil)
        cache.merge([partial, old], now: iso("2026-12-07T09:00:00+01:00"), time: paris)
        #expect(cache.days == [partial])
        // Pour le total, le journalier complet vaut mieux qu'une courbe trouée.
        cache.merge([totalOnly], now: iso("2026-12-07T09:00:00+01:00"), time: paris)
        #expect(cache.days == [totalOnly])
        cache.merge([partial], now: iso("2026-12-07T09:00:00+01:00"), time: paris)
        #expect(cache.days == [totalOnly])
        cache.merge([full], now: iso("2026-12-07T09:00:00+01:00"), time: paris)
        cache.merge([totalOnly], now: iso("2026-12-07T09:00:00+01:00"), time: paris)
        #expect(cache.days == [full])
    }
}

struct ConsoClientErrorTests {
    private func error(status: Int, body: String) async -> ConsoAPIError? {
        let transport = ConsoStubTransport { _ in .init(status: status, body: body) }
        let client = ConsoAPIClient(transport: transport, time: .paris, userAgent: "Totem-iPad/test")
        let request = EnergyFetchRequest(route: .loadCurve, start: iso("2026-12-06T00:00:00+01:00"), end: iso("2026-12-07T00:00:00+01:00"))
        do {
            _ = try await client.fetch(request, prm: "12345678901234", token: "test.jeton.factice")
            return nil
        } catch {
            return error
        }
    }

    /// Le détail d'Enedis peut citer le PRM : il ne doit jamais remonter dans le message.
    @Test func messagesKeepOnlyTheStatusCode() async {
        let leaky = #"{"status":400,"message":"PRM 12345678901234 inconnu","error":{"error":"ADAM-ERR0123","error_description":"PRM 12345678901234 inconnu"}}"#
        let rejected = await error(status: 400, body: leaky)
        #expect(rejected == .rejected(400))
        #expect(rejected?.message.contains("12345678901234") == false)
        #expect(await error(status: 403, body: leaky) == .rejected(403))
        #expect(await error(status: 403, body: ConsoFixtures.blockedPage) == .blocked)
        #expect(await error(status: 401, body: ConsoFixtures.unauthorized) == .unauthorized)
        #expect(await error(status: 404, body: leaky) == .notFound)
        #expect(await error(status: 502, body: leaky) == .server(502))
        #expect(await error(status: 200, body: "<html>") == .unreadable)
    }
}
