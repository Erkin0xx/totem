import Foundation
import Testing
@testable import Totem

struct TimeContextTests {
    let paris = TimeContext.paris

    @Test func isoOutputCarriesLocalOffset() {
        #expect(paris.iso8601(iso("2026-12-07T08:30:00Z")) == "2026-12-07T09:30:00+01:00")
        #expect(paris.iso8601(iso("2026-07-14T08:30:00Z")) == "2026-07-14T10:30:00+02:00")
        let newYork = TimeContext(timeZone: TimeZone(identifier: "America/New_York")!)
        #expect(newYork.iso8601(iso("2026-12-07T08:30:00Z")) == "2026-12-07T03:30:00-05:00")
    }

    @Test func wallClockToInstantAcrossDaylightSaving() {
        let nine30 = WallClock(hour: 9, minute: 30)
        #expect(paris.date(on: iso("2026-03-28T12:00:00Z"), at: nine30) == iso("2026-03-28T08:30:00Z"))
        #expect(paris.date(on: iso("2026-03-30T12:00:00Z"), at: nine30) == iso("2026-03-30T07:30:00Z"))
        let date = paris.date(on: iso("2026-03-28T12:00:00Z"), at: nine30)
        #expect(paris.wallClock(of: date) == nine30)
    }

    @Test func nonexistentHourMovesForward() {
        // 29 mars 2026 : 2:00 passe à 3:00 à Paris.
        let date = paris.date(on: iso("2026-03-29T12:00:00Z"), at: WallClock(hour: 2, minute: 30))
        #expect(date >= iso("2026-03-29T01:00:00Z"))
        #expect(paris.calendar.component(.day, from: date) == 29)
    }

    @Test func startOfDay() {
        let now = iso("2026-12-06T23:30:00Z")
        #expect(paris.startOfDay(now) == iso("2026-12-07T00:00:00+01:00"))
        #expect(paris.startOfDay(now, offsetDays: 1) == iso("2026-12-08T00:00:00+01:00"))
        #expect(paris.startOfDay(iso("2026-03-29T12:00:00Z"), offsetDays: 1) == iso("2026-03-30T00:00:00+02:00"))
    }

    @Test func weekdays() {
        #expect(paris.weekday(of: iso("2026-12-07T10:00:00+01:00")) == .monday)
        #expect(paris.weekday(of: iso("2026-12-06T23:30:00+01:00")) == .sunday)
        #expect(Weekday.saturday.isWeekend)
        #expect(!Weekday.friday.isWeekend)
    }

    @Test func dayIntervalLastsTwentyThreeHoursOnSpringForward() {
        let interval = paris.dayInterval(containing: iso("2026-03-29T12:00:00Z"))
        #expect(interval.duration == 23 * 3600)
    }
}
