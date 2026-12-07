import Foundation
import Testing
@testable import Totem

struct WifiQRPayloadTests {
    @Test func escapesSpecialCharacters() {
        #expect(WifiQRPayload.escape(#"a\b;c,d:e"f"#) == #"a\\b\;c\,d\:e\"f"#)
        #expect(WifiQRPayload.escape("Maison Été") == "Maison Été")
    }

    @Test func buildsTheWPAPayload() {
        #expect(WifiQRPayload.make(ssid: "Invités", password: "pa;ss:wo,rd") == #"WIFI:T:WPA;S:Invités;P:pa\;ss\:wo\,rd;;"#)
        #expect(WifiQRPayload.make(ssid: #"Le "Wi-Fi""#, password: #"\"#) == #"WIFI:T:WPA;S:Le \"Wi-Fi\";P:\\;;"#)
    }

    @Test func openNetworkAndMissingSSID() {
        #expect(WifiQRPayload.make(ssid: "Libre", password: nil) == "WIFI:T:nopass;S:Libre;;")
        #expect(WifiQRPayload.make(ssid: "Libre", password: "") == "WIFI:T:nopass;S:Libre;;")
        #expect(WifiQRPayload.make(ssid: "", password: "x") == nil)
    }
}

struct GuestRulesTests {
    let now = iso("2026-12-07T20:00:00+01:00")

    @Test func exitCodeFormat() {
        #expect(GuestRules.isValidExitCode("0427"))
        #expect(!GuestRules.isValidExitCode("427"))
        #expect(!GuestRules.isValidExitCode("04271"))
        #expect(!GuestRules.isValidExitCode("04a7"))
        #expect(!GuestRules.isValidExitCode("٠١٢٣"))
    }

    @Test func guestScenesFollowTheChoiceThenFallBack() {
        let scenes = ["a", "b", "c"].map { HueScene(id: $0, name: $0.uppercased()) }
        #expect(GuestRules.scenes(scenes, chosenIds: ["c", "zz", "a", "b"]).map(\.id) == ["c", "a"])
        #expect(GuestRules.scenes(scenes, chosenIds: []).map(\.id) == ["a", "b"])
        #expect(GuestRules.scenes(scenes, chosenIds: ["zz"]).map(\.id) == ["a", "b"])
    }

    @Test func rightCodeExits() {
        var guardian = GuestExitGuard()
        #expect(guardian.attempt("1234", expected: "1234", at: now) == .accepted)
    }

    @Test func noCodeConfiguredMeansFreeExit() {
        var guardian = GuestExitGuard()
        #expect(guardian.attempt("", expected: nil, at: now) == .accepted)
        #expect(guardian.attempt("9999", expected: "", at: now) == .accepted)
    }

    @Test func threeFreeAttemptsThenAGrowingDelay() {
        var guardian = GuestExitGuard()
        #expect(guardian.attempt("0000", expected: "1234", at: now) == .rejected(remainingAttempts: 2))
        #expect(guardian.attempt("0000", expected: "1234", at: now) == .rejected(remainingAttempts: 1))
        #expect(guardian.attempt("0000", expected: "1234", at: now) == .locked(until: now.addingTimeInterval(30)))
        // Pendant l'attente, même le bon code est refusé.
        #expect(guardian.attempt("1234", expected: "1234", at: now.addingTimeInterval(10)) == .locked(until: now.addingTimeInterval(30)))
        #expect(guardian.lockRemaining(at: now.addingTimeInterval(10)) == 20)
        let later = now.addingTimeInterval(31)
        #expect(guardian.attempt("0000", expected: "1234", at: later) == .locked(until: later.addingTimeInterval(60)))
        let evenLater = later.addingTimeInterval(61)
        #expect(guardian.attempt("0000", expected: "1234", at: evenLater) == .locked(until: evenLater.addingTimeInterval(120)))
        #expect(guardian.attempt("1234", expected: "1234", at: evenLater.addingTimeInterval(121)) == .accepted)
        #expect(guardian == GuestExitGuard())
    }

    @Test func delayIsCapped() {
        var guardian = GuestExitGuard()
        var date = now
        for _ in 0..<20 {
            _ = guardian.attempt("0000", expected: "1234", at: date)
            date = date.addingTimeInterval(GuestExitGuard.maxDelay + 1)
        }
        #expect(guardian.attempt("0000", expected: "1234", at: date) == .locked(until: date.addingTimeInterval(GuestExitGuard.maxDelay)))
    }

    @Test func guardRoundTripsAndDecodesTolerantly() throws {
        var guardian = GuestExitGuard()
        for _ in 0..<3 { _ = guardian.attempt("0000", expected: "1234", at: now) }
        let data = try JSONCoding.encoder.encode(guardian)
        #expect(try JSONCoding.decoder.decode(GuestExitGuard.self, from: data) == guardian)
        let broken = Data(#"{"failures":"beaucoup","lockedUntil":42}"#.utf8)
        #expect(try JSONCoding.decoder.decode(GuestExitGuard.self, from: broken) == GuestExitGuard())
    }

    @Test func storedLockNeverExceedsTheCap() {
        var guardian = GuestExitGuard()
        for _ in 0..<3 { _ = guardian.attempt("0000", expected: "1234", at: now) }
        // L'horloge a reculé d'une journée depuis l'enregistrement.
        let earlier = now.addingTimeInterval(-86_400)
        #expect(guardian.capped(at: earlier).lockRemaining(at: earlier) == GuestExitGuard.maxDelay)
        #expect(guardian.capped(at: now) == guardian)
    }
}

struct StandbyRulesTests {
    let last = iso("2026-12-07T15:00:00+01:00")

    @Test func entersAfterTheDelay() {
        #expect(!StandbyRules.shouldEnter(now: last.addingTimeInterval(299), lastInteraction: last, afterMinutes: 5, blockers: .init()))
        #expect(StandbyRules.shouldEnter(now: last.addingTimeInterval(300), lastInteraction: last, afterMinutes: 5, blockers: .init()))
    }

    @Test func zeroMeansNever() {
        #expect(!StandbyRules.shouldEnter(now: last.addingTimeInterval(86_400), lastInteraction: last, afterMinutes: 0, blockers: .init()))
    }

    @Test func blockers() {
        let late = last.addingTimeInterval(3600)
        let cases: [StandbyBlockers] = [
            StandbyBlockers(isTimerRinging: true),
            StandbyBlockers(isCooking: true),
            StandbyBlockers(isGuestMode: true),
            StandbyBlockers(isGoodNight: true),
            StandbyBlockers(isBlackout: true),
            StandbyBlockers(isStandbyShown: true),
        ]
        for blockers in cases {
            #expect(!StandbyRules.shouldEnter(now: late, lastInteraction: last, afterMinutes: 5, blockers: blockers))
        }
    }

    @Test func nextEventPrefersTimedEvents() {
        let now = iso("2026-12-07T10:00:00+01:00")
        func event(_ id: String, _ start: String, _ end: String, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(id: id, title: id, start: iso(start), end: iso(end), isAllDay: allDay, calendarId: "c")
        }
        let events = [
            event("journee", "2026-12-07T00:00:00+01:00", "2026-12-08T00:00:00+01:00", allDay: true),
            event("passe", "2026-12-07T08:00:00+01:00", "2026-12-07T09:00:00+01:00"),
            event("midi", "2026-12-07T12:00:00+01:00", "2026-12-07T13:00:00+01:00"),
            event("encours", "2026-12-07T09:30:00+01:00", "2026-12-07T10:30:00+01:00"),
        ]
        #expect(StandbyRules.nextEvent(events, now: now)?.id == "encours")
        #expect(StandbyRules.nextEvent(Array(events.prefix(2)), now: now)?.id == "journee")
        #expect(StandbyRules.nextEvent([events[1]], now: now) == nil)
    }
}

struct GoodNightRulesTests {
    let time = TimeContext.paris

    @Test func summaryDayIsTomorrowExceptLateAtNight() {
        #expect(GoodNightRules.summaryDay(now: iso("2026-12-07T22:30:00+01:00"), time: time) == iso("2026-12-08T00:00:00+01:00"))
        #expect(GoodNightRules.summaryDay(now: iso("2026-12-08T01:15:00+01:00"), time: time) == iso("2026-12-08T00:00:00+01:00"))
        #expect(GoodNightRules.summaryDay(now: iso("2026-12-08T05:00:00+01:00"), time: time) == iso("2026-12-09T00:00:00+01:00"))
    }

    @Test func summaryKeepsTomorrowEventsForecastAndBins() {
        // Lundi 7 décembre 2026 au soir : mardi, bac vert.
        let now = iso("2026-12-07T22:30:00+01:00")
        let events = [
            CalendarEvent(id: "ce-soir", title: "Ce soir", start: iso("2026-12-07T20:00:00+01:00"), end: iso("2026-12-07T21:00:00+01:00"), isAllDay: false, calendarId: "c"),
            CalendarEvent(id: "reunion", title: "Réunion", start: iso("2026-12-08T09:30:00+01:00"), end: iso("2026-12-08T10:30:00+01:00"), isAllDay: false, calendarId: "c"),
            CalendarEvent(id: "rtt", title: "RTT", start: iso("2026-12-08T00:00:00+01:00"), end: iso("2026-12-09T00:00:00+01:00"), isAllDay: true, calendarId: "c"),
            CalendarEvent(id: "apres", title: "Après", start: iso("2026-12-09T09:00:00+01:00"), end: iso("2026-12-09T10:00:00+01:00"), isAllDay: false, calendarId: "c"),
        ]
        let daily = [
            DayForecast(date: iso("2026-12-07T00:00:00+01:00"), minC: 3, maxC: 9, weatherCode: 2),
            DayForecast(date: iso("2026-12-08T00:00:00+01:00"), minC: 4, maxC: 11, weatherCode: 61, precipitationProbabilityMax: 80),
        ]
        let summary = GoodNightRules.summary(now: now, time: time, events: events, daily: daily, bins: BinSettings())
        #expect(summary.day == iso("2026-12-08T00:00:00+01:00"))
        #expect(summary.events.map(\.id) == ["rtt", "reunion"])
        #expect(summary.forecast?.maxC == 11)
        #expect(summary.bins.map(\.label) == ["Bac vert"])
    }

    @Test func binAlreadyDoneIsNotRepeated() {
        var bins = BinSettings()
        bins.doneCollectionDays = [iso("2026-12-08T00:00:00+01:00")]
        let summary = GoodNightRules.summary(now: iso("2026-12-07T22:30:00+01:00"), time: time, events: [], daily: [], bins: bins)
        #expect(summary.bins.isEmpty)
        #expect(summary.forecast == nil)
    }

    @Test func fadeSparesBedsideAndCharger() {
        func lamp(_ id: String, on: Bool = true, reachable: Bool = true) -> Light {
            Light(id: id, name: id, isOn: on, brightness: 50, supportsColor: false, supportsTemperature: false, isReachable: reachable)
        }
        let lights = [lamp("salon"), lamp("chevet"), lamp("prise"), lamp("eteinte", on: false), lamp("injoignable", reachable: false), lamp("cuisine")]
        #expect(GoodNightRules.lightsToFade(lights, bedsideId: "chevet", chargerId: "prise") == ["salon", "cuisine"])
        #expect(GoodNightRules.lightsToFade(lights, bedsideId: nil, chargerId: nil) == ["salon", "chevet", "prise", "cuisine"])
    }

    @Test func bedsidePatchRespectsCapabilities() {
        let warm = Light(id: "c", name: "Chevet", isOn: false, brightness: 80, supportsColor: true, supportsTemperature: true, isReachable: true)
        #expect(GoodNightRules.bedsidePatch(for: warm) == LightPatch(on: true, brightness: 10, mirek: 454, transitionMs: 15_000))
        let plain = Light(id: "p", name: "Simple", isOn: false, brightness: 80, supportsColor: false, supportsTemperature: false,
                          supportsDimming: false, isReachable: true)
        #expect(GoodNightRules.bedsidePatch(for: plain) == LightPatch(on: true, transitionMs: 15_000))
    }

    @Test func nextWakeHandlesMidnightAndDaylightSaving() {
        let seven = WallClock(hour: 7, minute: 0)
        #expect(GoodNightRules.nextWake(after: iso("2026-12-07T23:00:00+01:00"), at: seven, time: time) == iso("2026-12-08T07:00:00+01:00"))
        #expect(GoodNightRules.nextWake(after: iso("2026-12-08T01:00:00+01:00"), at: seven, time: time) == iso("2026-12-08T07:00:00+01:00"))
        #expect(GoodNightRules.nextWake(after: iso("2026-12-08T07:00:00+01:00"), at: seven, time: time) == iso("2026-12-09T07:00:00+01:00"))
        // Nuit du passage à l'heure d'été (29 mars 2026) : 7 h vaut 7 h +02:00.
        #expect(GoodNightRules.nextWake(after: iso("2026-03-28T23:30:00+01:00"), at: seven, time: time) == iso("2026-03-29T07:00:00+02:00"))
    }
}
