import Foundation
import Testing
@testable import Totem

private func clock(_ hour: Int, _ minute: Int) -> WallClock { WallClock(hour: hour, minute: minute) }

private let settings = WakeAlarmSettings(
    alarms: [clock(7, 15), clock(7, 30), clock(8, 0)],
    usual: [.monday: clock(7, 15), .tuesday: clock(7, 15), .wednesday: clock(7, 30), .thursday: clock(7, 15),
            .friday: clock(8, 0)]
)

struct WakeAlarmLabelTests {
    @Test func labelIsTotemThenTheClockTime() {
        #expect(WakeAlarmRules.label(clock(7, 15)) == "Totem 7:15")
        #expect(WakeAlarmRules.label(clock(8, 0)) == "Totem 8:00")
        #expect(WakeAlarmRules.label(clock(0, 5)) == "Totem 0:05")
        #expect(WakeAlarmRules.label(clock(23, 59)) == "Totem 23:59")
    }

    @Test func labelsAreReadBack() {
        for time in [clock(0, 0), clock(6, 45), clock(10, 5), clock(23, 59)] {
            #expect(WakeAlarmRules.time(fromLabel: WakeAlarmRules.label(time)) == time)
        }
        for label in ["Totem 07:15", "Totem 7:5", "totem 7:15", "Totem 24:00", "Totem 7:60", "Totem7:15", "Totem 7h15",
                      "Totem 7:15 ", "Réveil 7:15", "Totem -1:00"] {
            #expect(WakeAlarmRules.time(fromLabel: label) == nil, "\(label)")
        }
    }
}

struct WakeAlarmSettingsTests {
    @Test func alarmsAreSortedDedupedAndCapped() {
        var value = WakeAlarmSettings(alarms: [clock(8, 0), clock(7, 15), clock(8, 0), clock(25, 0)])
        #expect(value.alarms == [clock(7, 15), clock(8, 0)])
        let duplicate = value.add(clock(7, 15))
        let added = value.add(clock(6, 45))
        #expect(!duplicate)
        #expect(added)
        #expect(value.alarms.first == clock(6, 45))
        for minute in 0..<20 { value.add(clock(9, minute)) }
        #expect(value.alarms.count == WakeAlarmRules.maxAlarms)
    }

    @Test func usualAlarmMustBeDeclared() {
        var value = settings
        value.setUsual(clock(9, 0), for: .saturday)
        #expect(value.usual(for: .saturday) == nil)
        value.remove(clock(7, 15))
        #expect(value.usual(for: .monday) == nil)
        #expect(value.usual(for: .wednesday) == clock(7, 30))
    }

    @Test func decodingIsTolerant() throws {
        let json = #"{"alarms":[{"hour":7,"minute":15},"cassé",{"hour":30,"minute":0}],"usual":{"1":{"hour":7,"minute":15},"9":{"hour":7,"minute":15},"2":{"hour":8,"minute":0}}}"#
        let value = try JSONDecoder().decode(WakeAlarmSettings.self, from: Data(json.utf8))
        #expect(value.alarms == [clock(7, 15)])
        #expect(value.usual(for: .monday) == clock(7, 15))
        #expect(value.usual(for: .tuesday) == nil)
        #expect(try JSONDecoder().decode(WakeAlarmSettings.self, from: Data("{}".utf8)).isEmpty)
    }

    @Test func roundTripsThroughTheSettings() throws {
        var all = TotemSettings()
        all.wakeAlarms = settings
        let data = try JSONEncoder().encode(all)
        #expect(try JSONDecoder().decode(TotemSettings.self, from: data).wakeAlarms == settings)
    }
}

struct WakeAlarmTargetDayTests {
    let paris = TimeContext.paris

    @Test func eveningMeansTomorrow() {
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-08T22:30:00+01:00"), time: paris) == iso("2026-12-09T00:00:00+01:00"))
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-08T23:59:00+01:00"), time: paris) == iso("2026-12-09T00:00:00+01:00"))
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-08T08:00:00+01:00"), time: paris) == iso("2026-12-09T00:00:00+01:00"))
    }

    @Test func afterMidnightTheMorningToComeIsStillTheTarget() {
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-09T00:00:00+01:00"), time: paris) == iso("2026-12-09T00:00:00+01:00"))
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-09T00:30:00+01:00"), time: paris) == iso("2026-12-09T00:00:00+01:00"))
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-09T03:59:00+01:00"), time: paris) == iso("2026-12-09T00:00:00+01:00"))
        #expect(WakeAlarmRules.targetDay(now: iso("2026-12-09T04:00:00+01:00"), time: paris) == iso("2026-12-10T00:00:00+01:00"))
    }

    @Test func theHouseTimeZoneDecidesNotUTC() {
        let instant = iso("2026-12-09T03:30:00Z") // 4 h 30 à Paris, 3 h 30 en UTC
        #expect(WakeAlarmRules.targetDay(now: instant, time: paris) == iso("2026-12-10T00:00:00+01:00"))
        let utc = TimeContext(timeZone: TimeZone(identifier: "UTC")!)
        #expect(WakeAlarmRules.targetDay(now: instant, time: utc) == iso("2026-12-09T00:00:00Z"))
    }

    @Test func daylightSavingNightKeepsTheWallClockCutoff() {
        // Nuit du passage à l'heure d'été : 2 h devient 3 h.
        #expect(WakeAlarmRules.targetDay(now: iso("2027-03-28T03:30:00+02:00"), time: paris) == iso("2027-03-28T00:00:00+01:00"))
        #expect(WakeAlarmRules.targetDay(now: iso("2027-03-28T04:00:00+02:00"), time: paris) == iso("2027-03-29T00:00:00+02:00"))
        // Passage à l'heure d'hiver : 3 h redevient 2 h.
        #expect(WakeAlarmRules.targetDay(now: iso("2026-10-25T02:30:00+01:00"), time: paris) == iso("2026-10-25T00:00:00+02:00"))
    }
}

struct WakeAlarmDefaultTests {
    let paris = TimeContext.paris
    let wednesday = iso("2026-12-09T00:00:00+01:00")

    func facts(_ day: Date, status: DayStatusKind? = nil, holiday: String? = nil, readable: Bool = true) -> WakeDayFacts {
        WakeDayFacts(day: day, status: status, holiday: holiday, calendarReadable: readable)
    }

    @Test func ordinaryDayUsesTheUsualAlarm() {
        let choice = WakeAlarmRules.defaultChoice(facts(wednesday), settings: settings, time: paris)
        #expect(choice.enabled == [clock(7, 30)])
        #expect(choice.reason == nil)
        #expect(choice.isDefault)
        #expect(choice.alarms == settings.alarms)
    }

    @Test func leaveAndLimogesMeanNoAlarm() {
        for kind in [DayStatusKind.rtt, .cp, .limoges] {
            let choice = WakeAlarmRules.defaultChoice(facts(wednesday, status: kind), settings: settings, time: paris)
            #expect(choice.enabled.isEmpty, "\(kind)")
            #expect(choice.reason == kind.title)
        }
    }

    @Test func remoteWorkKeepsTheUsualAlarm() {
        let choice = WakeAlarmRules.defaultChoice(facts(wednesday, status: .jtt), settings: settings, time: paris)
        #expect(choice.enabled == [clock(7, 30)])
        #expect(choice.reason == nil)
    }

    @Test func eveOfAHolidayProposesNoAlarm() {
        let now = iso("2026-12-24T21:00:00+01:00")
        let day = WakeAlarmRules.targetDay(now: now, time: paris)
        let christmas = HolidayRules.computed(year: 2026, time: paris).first { $0.date == day }
        #expect(christmas?.name == "Jour de Noël")
        let choice = WakeAlarmRules.defaultChoice(facts(day, holiday: christmas?.name), settings: settings, time: paris)
        #expect(choice.enabled.isEmpty)
        #expect(WakeAlarmRules.reasonText(choice, now: now, time: paris) == "Demain : Jour de Noël")
    }

    @Test func weekendFollowsItsOwnUsualAlarm() {
        let saturday = iso("2026-12-12T00:00:00+01:00")
        #expect(WakeAlarmRules.defaultChoice(facts(saturday), settings: settings, time: paris).enabled.isEmpty)
        var withSaturday = settings
        withSaturday.setUsual(clock(8, 0), for: .saturday)
        #expect(WakeAlarmRules.defaultChoice(facts(saturday), settings: withSaturday, time: paris).enabled == [clock(8, 0)])
        let holidaySaturday = WakeAlarmRules.defaultChoice(facts(saturday, holiday: "Toussaint"), settings: withSaturday, time: paris)
        #expect(holidaySaturday.enabled.isEmpty)
        #expect(holidaySaturday.reason == "Toussaint")
    }

    @Test func unreadableCalendarIgnoresStatusesButNotHolidays() {
        let blind = WakeAlarmRules.defaultChoice(facts(wednesday, status: .rtt, readable: false), settings: settings, time: paris)
        #expect(blind.enabled == [clock(7, 30)])
        let holiday = WakeAlarmRules.defaultChoice(facts(wednesday, holiday: "8 mai", readable: false), settings: settings, time: paris)
        #expect(holiday.enabled.isEmpty)
    }

    @Test func noUsualAlarmMeansNoAlarm() {
        let bare = WakeAlarmSettings(alarms: [clock(7, 15)])
        #expect(WakeAlarmRules.defaultChoice(facts(wednesday), settings: bare, time: paris).enabled.isEmpty)
        #expect(WakeAlarmRules.defaultChoice(facts(wednesday), settings: WakeAlarmSettings(), time: paris).alarms.isEmpty)
    }

    @Test func reasonSaysTodayAfterMidnight() {
        let choice = WakeAlarmRules.defaultChoice(facts(wednesday, status: .rtt), settings: settings, time: paris)
        #expect(WakeAlarmRules.reasonText(choice, now: iso("2026-12-08T22:00:00+01:00"), time: paris) == "Demain : RTT")
        #expect(WakeAlarmRules.reasonText(choice, now: iso("2026-12-09T01:00:00+01:00"), time: paris) == "Aujourd'hui : RTT")
        let ordinary = WakeAlarmRules.defaultChoice(facts(wednesday), settings: settings, time: paris)
        #expect(WakeAlarmRules.reasonText(ordinary, now: iso("2026-12-08T22:00:00+01:00"), time: paris) == nil)
    }
}

struct WakeAlarmChoiceTests {
    let paris = TimeContext.paris
    let wednesday = iso("2026-12-09T00:00:00+01:00")

    var defaultChoice: WakeAlarmChoice {
        WakeAlarmRules.defaultChoice(WakeDayFacts(day: wednesday), settings: settings, time: paris)
    }

    @Test func erkisChoiceWinsOverTheDefault() {
        let stored = WakeAlarmChoice(day: wednesday, alarms: [clock(7, 15), clock(7, 30), clock(6, 0)],
                                     enabled: [clock(7, 15), clock(6, 0)], isDefault: false, reason: nil)
        let effective = WakeAlarmRules.effectiveChoice(stored: stored, defaultChoice: defaultChoice)
        #expect(effective.enabled == [clock(7, 15)])
        #expect(effective.alarms == settings.alarms)
        #expect(!effective.isDefault)
    }

    @Test func aStoredDefaultIsRecomputed() {
        let stale = WakeAlarmChoice(day: wednesday, alarms: settings.alarms, enabled: [], isDefault: true, reason: "RTT")
        #expect(WakeAlarmRules.effectiveChoice(stored: stale, defaultChoice: defaultChoice) == defaultChoice)
        let otherDay = WakeAlarmChoice(day: iso("2026-12-08T00:00:00+01:00"), alarms: settings.alarms, enabled: [],
                                       isDefault: false, reason: nil)
        #expect(WakeAlarmRules.effectiveChoice(stored: otherDay, defaultChoice: defaultChoice) == defaultChoice)
    }

    @Test func defaultIsWrittenOnlyWhenMissingOrChanged() {
        #expect(WakeAlarmRules.needsDefaultWrite(stored: nil, defaultChoice: defaultChoice))
        #expect(!WakeAlarmRules.needsDefaultWrite(stored: defaultChoice, defaultChoice: defaultChoice))
        var erki = defaultChoice
        erki.isDefault = false
        erki.enabled = []
        #expect(!WakeAlarmRules.needsDefaultWrite(stored: erki, defaultChoice: defaultChoice))
        var changed = defaultChoice
        changed.enabled = []
        changed.reason = "RTT"
        #expect(WakeAlarmRules.needsDefaultWrite(stored: defaultChoice, defaultChoice: changed))
    }

    @Test func aSelectionEqualToTheDefaultStaysADefault() {
        let same = WakeAlarmRules.savedChoice([clock(7, 30)], defaultChoice: defaultChoice)
        #expect(same.isDefault)
        let other = WakeAlarmRules.savedChoice([clock(7, 15), clock(6, 0)], defaultChoice: defaultChoice)
        #expect(!other.isDefault)
        #expect(other.enabled == [clock(7, 15)])
        #expect(other.day == wednesday)
    }

    @Test func summaryListsTheEnabledTimes() {
        var choice = defaultChoice
        #expect(WakeAlarmRules.summary(choice) == "7:30")
        choice.enabled = [clock(8, 0), clock(7, 15)]
        #expect(WakeAlarmRules.summary(choice) == "7:15 et 8:00")
        choice.enabled = Set(settings.alarms)
        #expect(WakeAlarmRules.summary(choice) == "7:15, 7:30 et 8:00")
        choice.enabled = []
        #expect(WakeAlarmRules.summary(choice) == "Aucun réveil")
    }
}

struct WakeAlarmMessageTests {
    let paris = TimeContext.paris
    let wednesday = iso("2026-12-09T00:00:00+01:00")

    @Test func notificationOpensTheShortcutWithoutAnySecret() {
        let choice = WakeAlarmChoice(day: wednesday, alarms: settings.alarms, enabled: [clock(7, 15)], isDefault: false)
        let message = WakeAlarmRules.message(choice, shortcutName: ShortcutCatalog.wakeAlarmsName, format: FrenchFormat(time: paris))
        #expect(message.title == "Réveils de demain")
        #expect(message.body == "Mercredi 9 décembre : 7:15. Touche pour régler les alarmes de l'iPhone.")
        #expect(message.tag == "reveils")
        #expect(message.click == nil)
        #expect(message.actions.count == 1)
        #expect(message.actions.first?.url.absoluteString == "shortcuts://run-shortcut?name=R%C3%A9veils%20de%20demain")
        #expect(message.actions.first?.kind == nil)
    }

    @Test func payloadMatchesTheFixtureReadByThePWA() throws {
        let choice = WakeAlarmChoice(day: wednesday, alarms: settings.alarms, enabled: [], isDefault: false, reason: "RTT")
        let message = WakeAlarmRules.message(choice, shortcutName: ShortcutCatalog.wakeAlarmsName, format: FrenchFormat(time: paris))
        let json = String(decoding: try WebPushPayload.encode(message), as: UTF8.self)
        #expect(json == #"{"actions":[{"label":"Régler les alarmes","url":"shortcuts://run-shortcut?name=R%C3%A9veils%20de%20demain"}],"body":"Mercredi 9 décembre : Aucun réveil. Touche pour régler les alarmes de l'iPhone.","tag":"reveils","title":"Réveils de demain"}"#)
    }

    @Test func catalogSlotIsTheWakeAlarmsShortcut() {
        let shortcut = ShortcutCatalog.all.first { $0.id == ShortcutCatalog.wakeAlarmsID }
        #expect(shortcut?.name == "Réveils de demain")
    }
}

struct WakeAlarmRowTests {
    let paris = TimeContext.paris
    let wednesday = iso("2026-12-09T00:00:00+01:00")

    @Test func rowMatchesTheMigrationColumns() throws {
        let choice = WakeAlarmChoice(day: wednesday, alarms: settings.alarms, enabled: [clock(8, 0), clock(7, 15)],
                                     isDefault: false, reason: nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(WakeAlarmChoiceRow(choice, time: paris)), as: UTF8.self)
        #expect(json == #"{"day":"2026-12-09","enabled":["Totem 7:15","Totem 8:00"],"is_default":false,"labels":["Totem 7:15","Totem 7:30","Totem 8:00"],"reason":null}"#)
    }

    @Test func rowIsReadBackAndUnknownLabelsAreDropped() throws {
        let json = #"[{"day":"2026-12-09","labels":["Totem 7:15","Réveil 9:00","Totem 8:00"],"enabled":["Totem 8:00","Totem 6:00"],"is_default":true,"reason":"RTT","updated_at":"2026-12-08T21:00:00+00:00"}]"#
        let rows = try SupabaseRowDecoding.decodeList(WakeAlarmChoiceRow.self, from: Data(json.utf8), table: "wake_alarm_choices")
        let choice = try #require(rows.first?.model(time: paris))
        #expect(choice.day == wednesday)
        #expect(choice.alarms == [clock(7, 15), clock(8, 0)])
        #expect(choice.enabled == [clock(8, 0)])
        #expect(choice.isDefault)
        #expect(choice.reason == "RTT")
    }

    @Test func newAlarmProposesSevenOClockThenTheNextFreeQuarter() {
        #expect(WakeAlarmRules.suggestedNewAlarm(existing: []) == WallClock(hour: 7, minute: 0))
        #expect(WakeAlarmRules.suggestedNewAlarm(existing: [WallClock(hour: 6, minute: 30)]) == WallClock(hour: 7, minute: 0))
        #expect(WakeAlarmRules.suggestedNewAlarm(existing: [WallClock(hour: 7, minute: 0), WallClock(hour: 7, minute: 15)])
                == WallClock(hour: 7, minute: 30))
    }
}
