import Foundation
import Testing
@testable import Totem

struct DemoWallClockTests {
    @Test func theWallClockShowsTheDemoHourOfEachMoment() {
        // 23:20 UTC (0:20 à Paris), puis 9:05 UTC.
        for now in [Date(timeIntervalSince1970: 1_796_688_000 + 23 * 3600 + 20 * 60),
                    Date(timeIntervalSince1970: 1_796_688_000 + 9 * 3600 + 5 * 60)] {
            for period in DayPeriod.allCases {
                let zone = DemoWallClock.timeZone(for: period, at: now)!
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = zone
                let parts = calendar.dateComponents([.hour, .minute], from: now)
                #expect(parts.hour! * 60 + parts.minute! == DemoWallClock.minutes(for: period))
                #expect((-12 * 3600...14 * 3600).contains(zone.secondsFromGMT(for: now)))
            }
        }
    }
}
