import Foundation
import Testing
@testable import Totem

struct FrenchFormatTests {
    let format = FrenchFormat.paris
    let now = iso("2026-12-06T21:42:00+01:00")

    @Test func longDate() {
        #expect(format.longDate(now) == "Dimanche 6 décembre")
        #expect(format.longDate(iso("2027-01-01T10:00:00+01:00")) == "Vendredi 1er janvier")
    }

    @Test func clock() {
        #expect(format.clock(now) == "21:42")
        #expect(format.clock(iso("2026-12-07T09:05:00+01:00")) == "9:05")
        #expect(format.clock(iso("2026-12-07T00:00:00+01:00")) == "0:00")
    }

    @Test func spokenClock() {
        #expect(format.spokenClock(now) == "21 h 42")
        #expect(format.spokenClock(iso("2026-12-07T09:05:00+01:00")) == "9 h 05")
        #expect(format.spokenClock(iso("2026-12-07T14:00:00+01:00")) == "14 h")
        #expect(format.spokenClock(iso("2026-12-07T00:30:00+01:00")) == "0 h 30")
    }

    @Test func daysFromNowCountsCivilDays() {
        let time = TimeContext.paris
        #expect(time.daysBetween(now, iso("2026-12-07T00:10:00+01:00")) == 1)
        #expect(time.daysBetween(now, iso("2026-12-06T23:59:00+01:00")) == 0)
        let utc = TimeContext(timeZone: TimeZone(identifier: "UTC")!)
        #expect(utc.daysBetween(now, iso("2026-12-07T00:10:00+01:00")) == 0)
    }

    @Test func relativeDay() {
        #expect(format.relativeDay(now, now: now) == "Aujourd'hui")
        #expect(format.relativeDay(iso("2026-12-07T09:30:00+01:00"), now: now) == "Demain")
        #expect(format.relativeDay(iso("2026-12-05T09:30:00+01:00"), now: now) == "Hier")
        #expect(format.relativeDay(iso("2026-12-08T09:30:00+01:00"), now: now) == "Mardi 8")
        #expect(format.relativeDay(iso("2026-12-08T09:30:00+01:00"), now: now, short: true) == "Mar. 8")
    }

    @Test func eventTimes() {
        let meetingStart = iso("2026-12-07T09:30:00+01:00")
        let meetingEnd = iso("2026-12-07T10:30:00+01:00")
        #expect(format.eventTime(start: meetingStart, isAllDay: false) == "9:30")
        #expect(format.eventWhen(start: meetingStart, end: meetingEnd, isAllDay: false, now: now) == "Demain 9:30")

        let birthday = iso("2026-12-10T00:00:00+01:00")
        #expect(format.eventTime(start: birthday, isAllDay: true) == "Journée")
        #expect(format.eventWhen(start: birthday, end: iso("2026-12-11T00:00:00+01:00"), isAllDay: true, now: now) == "Jeu. 10")

        let film = iso("2026-12-06T21:00:00+01:00")
        #expect(format.eventWhen(start: film, end: iso("2026-12-06T23:00:00+01:00"), isAllDay: false, now: now) == "En ce moment")
    }

    @Test func trackTime() {
        #expect(format.trackTime(134) == "2:14")
        #expect(format.trackTime(245.9) == "4:05")
        #expect(format.trackTime(3725) == "1:02:05")
        #expect(format.trackTime(-3) == "0:00")
        #expect(format.trackTime(.nan) == "0:00")
    }

    @Test func progress() {
        #expect(abs(progressRatio(position: 134, duration: 245) - 0.547) < 0.001)
        #expect(progressRatio(position: 300, duration: 245) == 1)
        #expect(progressRatio(position: 10, duration: nil) == 0)
        #expect(progressRatio(position: 10, duration: 0) == 0)
    }

    @Test func temperatureAndPercent() {
        #expect(format.temperature(9.2) == "9°")
        #expect(format.temperature(-0.4) == "0°")
        #expect(format.temperature(-2.5) == "-2°")
        #expect(format.percent(69.6) == "70\u{00A0}%")
    }

    @Test func jsRoundingGoesTowardPositiveInfinity() {
        #expect(jsRound(-2.5) == -2)
        #expect(jsRound(2.5) == 3)
        #expect(jsRound(-2.6) == -3)
    }
}
