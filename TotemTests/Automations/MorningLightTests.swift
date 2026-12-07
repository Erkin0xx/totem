import Foundation
import Testing
@testable import Totem

struct WorkdayRuleTests {
    let paris = TimeContext.paris

    private func verdict(_ day: String, holiday: Bool = false, statuses: [DayStatus] = [], readable: Bool = true) -> DayVerdict {
        WorkdayRule.verdict(for: iso(day), isHoliday: holiday, statuses: statuses, calendarReadable: readable, time: paris)
    }

    @Test func weekdaysWithoutStatusAreOfficeDays() {
        for day in ["2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11"] {
            #expect(verdict("\(day)T08:40:00+01:00") == .office)
        }
    }

    @Test func weekendIsNeverAnOfficeDay() {
        #expect(verdict("2026-12-12T08:40:00+01:00") == .weekend)
        #expect(verdict("2026-12-13T08:40:00+01:00") == .weekend)
        #expect(verdict("2026-12-12T08:40:00+01:00", readable: false) == .weekend)
    }

    @Test(arguments: DayStatusKind.allCases)
    func everyStatusCancelsTheOfficeDay(kind: DayStatusKind) {
        let statuses = [status(kind, from: "2026-12-08T00:00:00+01:00", through: "2026-12-08T00:00:00+01:00")]
        #expect(verdict("2026-12-08T08:40:00+01:00", statuses: statuses) == .status(kind))
        #expect(verdict("2026-12-07T08:40:00+01:00", statuses: statuses) == .office)
        #expect(verdict("2026-12-09T08:40:00+01:00", statuses: statuses) == .office)
    }

    @Test func multiDayStatusCoversEachDay() {
        let statuses = [status(.cp, from: "2026-12-21T00:00:00+01:00", through: "2026-12-24T00:00:00+01:00")]
        for day in ["2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24"] {
            #expect(verdict("\(day)T08:40:00+01:00", statuses: statuses) == .status(.cp))
        }
    }

    @Test(arguments: ["2026-01-01", "2026-04-06", "2026-05-01", "2026-05-14", "2026-05-25", "2026-07-14", "2026-11-11", "2026-12-25"])
    func holidaysFromTheLocalCalculation(day: String) {
        let date = iso("\(day)T08:40:00+01:00")
        let year = paris.calendar.component(.year, from: date)
        let isHoliday = HolidayRules.computed(year: year, time: paris).contains { $0.date == paris.startOfDay(date) }
        #expect(isHoliday)
        #expect(WorkdayRule.verdict(for: date, isHoliday: isHoliday, statuses: [], calendarReadable: true, time: paris) == .holiday)
    }

    @Test func holidayWinsOverMissingCalendar() {
        #expect(verdict("2026-12-25T08:40:00+01:00", holiday: true, readable: false) == .holiday)
    }

    @Test func unreadableCalendarIsNotAnOfficeDay() {
        #expect(verdict("2026-12-07T08:40:00+01:00", readable: false) == .calendarUnavailable)
        #expect(!DayVerdict.calendarUnavailable.isOffice)
    }
}

struct MorningLightRuleTests {
    let paris = TimeContext.paris
    var settings: AutomationSettings = {
        var settings = AutomationSettings()
        settings.morningRoomId = "chambre"
        return settings
    }()

    private func run(_ date: String, verdict: DayVerdict? = .office, presence: PresenceState = .present,
                     state: inout MorningLightState, settings: AutomationSettings? = nil) -> MorningLightAction? {
        MorningLightRule.evaluate(now: iso(date), settings: settings ?? self.settings, verdict: verdict, presence: presence,
                                  state: &state, time: paris)
    }

    @Test func turnsOnAtStartAndOffAtEndOnce() {
        var state = MorningLightState()
        #expect(run("2026-12-07T08:39:00+01:00", state: &state) == nil)
        #expect(run("2026-12-07T08:40:00+01:00", state: &state) == .turnOn(roomId: "chambre"))
        #expect(run("2026-12-07T08:41:00+01:00", state: &state) == nil)
        #expect(run("2026-12-07T09:09:00+01:00", state: &state) == nil)
        #expect(run("2026-12-07T09:10:00+01:00", state: &state) == .turnOff(roomId: "chambre"))
        #expect(run("2026-12-07T09:11:00+01:00", state: &state) == nil)
        // Le lendemain, tout recommence.
        #expect(run("2026-12-08T08:40:00+01:00", state: &state) == .turnOn(roomId: "chambre"))
    }

    @Test func staleStartIsNotReplayedAfterTheWindow() {
        var state = MorningLightState()
        #expect(run("2026-12-07T09:30:00+01:00", state: &state) == nil)
        #expect(state.litDay == nil)
        #expect(run("2026-12-07T09:10:00+01:00", state: &state) == nil)
    }

    @Test func lateStartInsideTheWindowStillTurnsOn() {
        var state = MorningLightState()
        #expect(run("2026-12-07T09:05:00+01:00", state: &state) == .turnOn(roomId: "chambre"))
    }

    @Test func waitsForTheVerdictInsideTheWindow() {
        var state = MorningLightState()
        #expect(run("2026-12-07T08:40:00+01:00", verdict: nil, state: &state) == nil)
        #expect(run("2026-12-07T08:44:00+01:00", verdict: .office, state: &state) == .turnOn(roomId: "chambre"))
    }

    @Test func persistedStateSurvivesARestart() throws {
        var state = MorningLightState()
        _ = run("2026-12-07T08:40:00+01:00", state: &state)
        let data = try JSONCoding.encoder.encode(state)
        var restored = try JSONCoding.decoder.decode(MorningLightState.self, from: data)
        #expect(run("2026-12-07T08:50:00+01:00", state: &restored) == nil)
        #expect(run("2026-12-07T09:10:00+01:00", state: &restored) == .turnOff(roomId: "chambre"))
    }

    @Test func offIsCaughtUpForAnHourThenGivenUp() {
        var state = MorningLightState()
        _ = run("2026-12-07T08:40:00+01:00", state: &state)
        var late = state
        #expect(run("2026-12-07T10:05:00+01:00", state: &late) == .turnOff(roomId: "chambre"))
        var tooLate = state
        #expect(run("2026-12-07T10:10:00+01:00", state: &tooLate) == .offMissed(roomId: "chambre"))
        #expect(run("2026-12-07T10:11:00+01:00", state: &tooLate) == nil)
    }

    @Test func offTargetsTheRoomThatWasLit() {
        var state = MorningLightState()
        _ = run("2026-12-07T08:40:00+01:00", state: &state)
        var changed = settings
        changed.morningRoomId = "salon"
        #expect(run("2026-12-07T09:10:00+01:00", state: &state, settings: changed) == .turnOff(roomId: "chambre"))
    }

    @Test(arguments: [DayVerdict.weekend, .holiday, .status(.rtt), .status(.limoges), .calendarUnavailable])
    func nonOfficeDaysAreSkippedOnce(verdict: DayVerdict) {
        var state = MorningLightState()
        #expect(run("2026-12-07T08:40:00+01:00", verdict: verdict, state: &state) == .skipped(verdict))
        #expect(run("2026-12-07T08:41:00+01:00", verdict: verdict, state: &state) == nil)
        #expect(run("2026-12-07T09:10:00+01:00", verdict: verdict, state: &state) == nil)
    }

    @Test func nobodyHomeNoLight() {
        var state = MorningLightState()
        #expect(run("2026-12-07T08:40:00+01:00", presence: .absent, state: &state) == .skippedAbsent)
        var unknown = MorningLightState()
        #expect(run("2026-12-07T08:40:00+01:00", presence: .unknown, state: &unknown) == .turnOn(roomId: "chambre"))
    }

    @Test func disabledOrWithoutRoomDoesNothing() {
        var disabled = settings
        disabled.morningLightEnabled = false
        var state = MorningLightState()
        #expect(run("2026-12-07T08:40:00+01:00", state: &state, settings: disabled) == nil)
        var noRoom = settings
        noRoom.morningRoomId = nil
        #expect(run("2026-12-07T08:40:00+01:00", state: &state, settings: noRoom) == nil)
        var inverted = settings
        inverted.morningOff = WallClock(hour: 8, minute: 0)
        #expect(run("2026-12-07T08:40:00+01:00", state: &state, settings: inverted) == nil)
    }

    @Test func customHoursAndRoom() {
        var custom = settings
        custom.morningOn = WallClock(hour: 7, minute: 15)
        custom.morningOff = WallClock(hour: 7, minute: 45)
        custom.morningRoomId = "salon"
        var state = MorningLightState()
        #expect(run("2026-12-07T07:14:00+01:00", state: &state, settings: custom) == nil)
        #expect(run("2026-12-07T07:15:00+01:00", state: &state, settings: custom) == .turnOn(roomId: "salon"))
        #expect(run("2026-12-07T07:45:00+01:00", state: &state, settings: custom) == .turnOff(roomId: "salon"))
    }

    // MARK: Changements d'heure

    /// Évalue chaque minute (en temps UTC, comme l'horloge du moteur) et rend les actions avec leur instant.
    private func sweep(from start: String, to end: String, settings: AutomationSettings,
                       verdict: (Date) -> DayVerdict) -> [(Date, MorningLightAction)] {
        var state = MorningLightState()
        var actions: [(Date, MorningLightAction)] = []
        var now = iso(start)
        let last = iso(end)
        while now < last {
            if let action = MorningLightRule.evaluate(now: now, settings: settings, verdict: verdict(now), presence: .present,
                                                      state: &state, time: paris) {
                actions.append((now, action))
            }
            now = now.addingTimeInterval(60)
        }
        return actions
    }

    private func weekdayVerdict(_ date: Date) -> DayVerdict {
        paris.weekday(of: date).isWeekend ? .weekend : .office
    }

    @Test func springForwardMondayAt840HappensOnce() {
        // Passage à l'heure d'été dans la nuit du dimanche 29 mars 2026 : 2:00 devient 3:00.
        let actions = sweep(from: "2026-03-28T00:00:00+01:00", to: "2026-03-30T12:00:00+02:00", settings: settings,
                            verdict: weekdayVerdict)
        let lit = actions.filter { if case .turnOn = $0.1 { true } else { false } }
        let off = actions.filter { if case .turnOff = $0.1 { true } else { false } }
        #expect(lit.map(\.0) == [iso("2026-03-30T06:40:00Z")])
        #expect(off.map(\.0) == [iso("2026-03-30T07:10:00Z")])
        #expect(actions.filter { $0.1 == .skipped(.weekend) }.count == 2)
    }

    @Test func fallBackMondayAt840HappensOnce() {
        // Retour à l'heure d'hiver dans la nuit du dimanche 25 octobre 2026 : 3:00 redevient 2:00.
        let actions = sweep(from: "2026-10-24T00:00:00+02:00", to: "2026-10-26T12:00:00+01:00", settings: settings,
                            verdict: weekdayVerdict)
        let lit = actions.filter { if case .turnOn = $0.1 { true } else { false } }
        let off = actions.filter { if case .turnOff = $0.1 { true } else { false } }
        #expect(lit.map(\.0) == [iso("2026-10-26T07:40:00Z")])
        #expect(off.map(\.0) == [iso("2026-10-26T08:10:00Z")])
    }

    @Test func skippedHourFiresOnceAfterTheGap() {
        var night = settings
        night.morningOn = WallClock(hour: 2, minute: 30)
        night.morningOff = WallClock(hour: 4, minute: 0)
        let actions = sweep(from: "2026-03-29T00:00:00+01:00", to: "2026-03-29T06:00:00+02:00", settings: night,
                            verdict: { _ in .office })
        let lit = actions.filter { if case .turnOn = $0.1 { true } else { false } }
        #expect(lit.count == 1)
        // 2:30 n'existe pas ce jour-là : l'allumage a lieu après le saut, à 3:xx heure d'été.
        #expect(lit.first.map { paris.wallClock(of: $0.0).hour } == 3)
        #expect(actions.filter { if case .turnOff = $0.1 { true } else { false } }.map(\.0) == [iso("2026-03-29T02:00:00Z")])
    }

    @Test func doubledHourFiresOnlyTheFirstTime() {
        var night = settings
        night.morningOn = WallClock(hour: 2, minute: 30)
        night.morningOff = WallClock(hour: 4, minute: 0)
        let actions = sweep(from: "2026-10-25T00:00:00+02:00", to: "2026-10-25T06:00:00+01:00", settings: night,
                            verdict: { _ in .office })
        #expect(actions.map(\.0) == [iso("2026-10-25T00:30:00Z"), iso("2026-10-25T03:00:00Z")])
        #expect(actions.map(\.1) == [.turnOn(roomId: "chambre"), .turnOff(roomId: "chambre")])
    }

    // MARK: Prochaine action

    private func outlook(from day: String, _ verdicts: [DayVerdict]) -> DayOutlook {
        let first = paris.startOfDay(iso(day))
        var map: [Date: DayVerdict] = [:]
        for (offset, verdict) in verdicts.enumerated() {
            map[paris.startOfDay(first, offsetDays: offset)] = verdict
        }
        return DayOutlook(verdicts: map, computedAt: first)
    }

    @Test func nextOnSkipsWeekendsAndStatuses() {
        // Vendredi 11 décembre à 10:00, lundi 14 en RTT.
        let days = outlook(from: "2026-12-11T00:00:00+01:00",
                           [.office, .weekend, .weekend, .status(.rtt), .office, .office, .office, .office])
        let next = MorningLightRule.nextOn(now: iso("2026-12-11T10:00:00+01:00"), settings: settings, outlook: days,
                                           state: MorningLightState(), time: paris)
        #expect(next == iso("2026-12-15T08:40:00+01:00"))
        let before = MorningLightRule.nextOn(now: iso("2026-12-11T07:00:00+01:00"), settings: settings, outlook: days,
                                             state: MorningLightState(), time: paris)
        #expect(before == iso("2026-12-11T08:40:00+01:00"))
    }

    @Test func statusTextsReadNaturally() {
        let format = FrenchFormat(time: paris)
        let days = outlook(from: "2026-12-11T00:00:00+01:00", Array(repeating: .weekend, count: 3) + Array(repeating: .office, count: 5))
        let names: (Room.ID) -> String? = { $0 == "chambre" ? "Chambre" : nil }
        let text = AutomationStatusText.nextMorningAction(now: iso("2026-12-11T10:00:00+01:00"), settings: settings,
                                                          outlook: days, state: MorningLightState(), roomName: names,
                                                          format: format)
        #expect(text == "Chambre : lumière allumée lundi 14 à 8:40")

        var state = MorningLightState()
        _ = run("2026-12-14T08:40:00+01:00", state: &state)
        let lit = AutomationStatusText.nextMorningAction(now: iso("2026-12-14T08:50:00+01:00"), settings: settings,
                                                         outlook: days, state: state, roomName: names, format: format)
        #expect(lit == "Chambre : lumière éteinte aujourd'hui à 9:10")

        let noCalendar = outlook(from: "2026-12-11T00:00:00+01:00", Array(repeating: .calendarUnavailable, count: 8))
        let denied = AutomationStatusText.nextMorningAction(now: iso("2026-12-11T10:00:00+01:00"), settings: settings,
                                                            outlook: noCalendar, state: MorningLightState(),
                                                            roomName: names, format: format)
        #expect(denied == "Agenda non relié : pas de lumière du matin")
    }

    @Test func tomorrowText() {
        let format = FrenchFormat(time: paris)
        #expect(AutomationStatusText.when(iso("2026-12-08T08:40:00+01:00"), now: iso("2026-12-07T20:00:00+01:00"),
                                          format: format) == "demain à 8:40")
    }
}
