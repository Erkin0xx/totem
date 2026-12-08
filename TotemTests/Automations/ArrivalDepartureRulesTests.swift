import Foundation
import Testing
@testable import Totem

@MainActor
struct ArrivalDepartureRulesTests {
    let paris = TimeContext.paris
    let hue = DemoHueService()
    let charger = DemoHueService.defaultChargerPlugId

    @Test func defaultArrivalRoomsAreLivingRoomAndEntrance() {
        let rooms = ArrivalDepartureRules.arrivalRooms(settings: AutomationSettings(), rooms: hue.rooms)
        #expect(rooms.map(\.name) == ["Salon", "Entrée"])
        var settings = AutomationSettings()
        settings.arrivalRoomIds = ["demo-cuisine"]
        #expect(ArrivalDepartureRules.arrivalRooms(settings: settings, rooms: hue.rooms).map(\.name) == ["Cuisine"])
    }

    @Test func ambianceKeepsLitLampsWithoutTheCharger() throws {
        let ambiance = try #require(ArrivalDepartureRules.ambiance(of: hue.lights, chargerId: charger, at: Date()))
        #expect(Set(ambiance.states.map(\.lightId)) == ["demo-lampadaire", "demo-buffet", "demo-table"])
        #expect(ambiance.states.allSatisfy { $0.isOn })
        let dark = hue.lights.map { light -> Light in
            var copy = light
            copy.isOn = light.id == charger
            return copy
        }
        #expect(ArrivalDepartureRules.ambiance(of: dark, chargerId: charger, at: Date()) == nil)
    }

    @Test func arrivalRestoresKeptLampsAndTurnsOnTheOtherRooms() throws {
        let ambiance = ArrivalDepartureRules.ambiance(of: hue.lights, chargerId: charger, at: Date())
        let rooms = ArrivalDepartureRules.arrivalRooms(settings: AutomationSettings(), rooms: hue.rooms)
        let plan = ArrivalDepartureRules.arrivalLights(rooms: rooms, lights: hue.lights, ambiance: ambiance,
                                                       restoreAmbiance: true, chargerId: charger)
        let restore = try #require(plan.restore)
        #expect(Set(restore.states.map(\.lightId)) == ["demo-lampadaire", "demo-buffet", "demo-table"])
        #expect(plan.roomIdsToTurnOn == ["demo-entree"])

        let plain = ArrivalDepartureRules.arrivalLights(rooms: rooms, lights: hue.lights, ambiance: ambiance,
                                                        restoreAmbiance: false, chargerId: charger)
        #expect(plain.restore == nil)
        #expect(plain.roomIdsToTurnOn == ["demo-salon", "demo-entree"])
    }

    @Test func forgottenLightsIgnoreTheCharger() {
        let names = ArrivalDepartureRules.forgottenLights(hue.lights, chargerId: charger).map(\.name)
        #expect(names == ["Lampadaire", "Buffet", "Table"])
    }

    @Test func unreachableLampsAreNeitherForgottenNorKept() {
        let lights = hue.lights.map { light -> Light in
            var copy = light
            if light.id == "demo-buffet" { copy.isReachable = false }
            return copy
        }
        #expect(ArrivalDepartureRules.forgottenLights(lights, chargerId: charger).map(\.name) == ["Lampadaire", "Table"])
        let kept = ArrivalDepartureRules.ambiance(of: lights, chargerId: charger, at: Date())?.states.map(\.lightId) ?? []
        #expect(Set(kept) == ["demo-lampadaire", "demo-table"])
    }

    @Test func morningDepartureWindow() {
        let settings = AutomationSettings()
        #expect(!ArrivalDepartureRules.isMorningDeparture(at: iso("2026-12-07T05:59:00+01:00"), settings: settings, time: paris))
        #expect(ArrivalDepartureRules.isMorningDeparture(at: iso("2026-12-07T06:00:00+01:00"), settings: settings, time: paris))
        #expect(ArrivalDepartureRules.isMorningDeparture(at: iso("2026-12-07T10:59:00+01:00"), settings: settings, time: paris))
        #expect(!ArrivalDepartureRules.isMorningDeparture(at: iso("2026-12-07T11:00:00+01:00"), settings: settings, time: paris))
    }

    private func weather(daily: Int?, hourly: [Int?] = []) -> WeatherSnapshot {
        let now = iso("2026-12-07T08:00:00+01:00")
        let day = paris.startOfDay(now)
        let hours = hourly.enumerated().map { index, chance in
            HourForecast(time: now.addingTimeInterval(Double(index) * 3600), temperatureC: 8, precipitationProbability: chance,
                         weatherCode: 61)
        }
        return WeatherSnapshot(current: CurrentWeather(temperatureC: 8, apparentC: 6, weatherCode: 3, isDay: true, windKmh: 10,
                                                       humidity: 80),
                               hourly: hours,
                               daily: [DayForecast(date: day, minC: 4, maxC: 11, weatherCode: 61, precipitationProbabilityMax: daily)],
                               fetchedAt: now)
    }

    private func message(_ text: String, createdAt: String = "2026-12-07T07:00:00+01:00") -> Message {
        Message(id: UUID(), text: text, author: "Claude", showFrom: nil, expiresAt: nil, createdAt: iso(createdAt))
    }

    @Test func umbrellaWhenRainIsLikely() {
        let now = iso("2026-12-07T08:00:00+01:00")
        let settings = AutomationSettings()
        let byDay = ArrivalDepartureRules.reminderItems(now: now, settings: settings, weather: weather(daily: 70), nowcast: nil,
                                                        messages: [], time: paris)
        // Sans prévision horaire, seule la probabilité du jour : le parapluie dès maintenant.
        #expect(byDay == ["Parapluie : pluie dès maintenant"])
        let byHour = ArrivalDepartureRules.reminderItems(now: now, settings: settings, weather: weather(daily: 20, hourly: [10, 55]),
                                                         nowcast: nil, messages: [], time: paris)
        #expect(byHour == ["Parapluie : pluie à 9:00"])
        let dry = ArrivalDepartureRules.reminderItems(now: now, settings: settings, weather: weather(daily: 40, hourly: [10, 20]),
                                                      nowcast: nil, messages: [], time: paris)
        #expect(dry.isEmpty)
        let noWeather = ArrivalDepartureRules.reminderItems(now: now, settings: settings, weather: nil, nowcast: nil,
                                                            messages: [], time: paris)
        #expect(noWeather.isEmpty)
    }

    @Test func umbrellaWhenRainIsAboutToStart() {
        let now = iso("2026-12-07T08:00:00+01:00")
        let slots = (0..<4).map { RainSlot(start: now.addingTimeInterval(Double($0) * 900), precipitationMm: $0 == 2 ? 0.5 : 0) }
        let items = ArrivalDepartureRules.reminderItems(now: now, settings: AutomationSettings(), weather: nil,
                                                        nowcast: RainNowcast(slots: slots, fetchedAt: now), messages: [],
                                                        time: paris)
        #expect(items == ["Parapluie : pluie à 8:30"])
    }

    @Test func rainNoteGivesTheStartTime() {
        let now = iso("2026-12-07T08:00:00+01:00")
        // Heure en cours au-dessus du seuil : dès maintenant ; plus tard : le début de cette heure.
        #expect(ArrivalDepartureRules.rainNote(now: now, threshold: 50, weather: weather(daily: 20, hourly: [60]),
                                               nowcast: nil, time: paris) == now)
        #expect(ArrivalDepartureRules.rainNote(now: now, threshold: 50, weather: weather(daily: 90, hourly: [10, 20, 70]),
                                               nowcast: nil, time: paris) == iso("2026-12-07T10:00:00+01:00"))
        // Prévision horaire sèche : la probabilité du jour ne suffit plus.
        #expect(ArrivalDepartureRules.rainNote(now: now, threshold: 50, weather: weather(daily: 90, hourly: [10, 20]),
                                               nowcast: nil, time: paris) == nil)
        // Après 21 h, ou prévision horaire déjà passée : rien, même si le jour était pluvieux.
        let late = iso("2026-12-07T21:30:00+01:00")
        #expect(ArrivalDepartureRules.rainNote(now: late, threshold: 50, weather: weather(daily: 90, hourly: []),
                                               nowcast: nil, time: paris) == nil)
        let afterHours = iso("2026-12-07T12:00:00+01:00")
        #expect(ArrivalDepartureRules.rainNote(now: afterHours, threshold: 50, weather: weather(daily: 90, hourly: [10, 20]),
                                               nowcast: nil, time: paris) == nil)
        // Heure de prévision décalée (fuseau ou données atypiques) : arrondie aux 5 minutes inférieures.
        var offset = weather(daily: 90, hourly: [])
        offset.hourly = [HourForecast(time: iso("2026-12-07T10:07:00+01:00"), temperatureC: 8, precipitationProbability: 70,
                                      weatherCode: 61)]
        #expect(ArrivalDepartureRules.rainNote(now: now, threshold: 50, weather: offset, nowcast: nil, time: paris)
                == iso("2026-12-07T10:05:00+01:00"))
        let ongoing = RainNowcast(slots: [RainSlot(start: now, precipitationMm: 0.6)], fetchedAt: now)
        #expect(ArrivalDepartureRules.rainNote(now: now, threshold: 50, weather: nil, nowcast: ongoing, time: paris) == now)
    }

    @Test func messagesOfTheDayFollowTheUmbrella() {
        let long = String(repeating: "a", count: 200)
        let items = ArrivalDepartureRules.reminderItems(now: iso("2026-12-07T08:00:00+01:00"), settings: AutomationSettings(),
                                                        weather: weather(daily: 80),
                                                        nowcast: nil, messages: [message("Rendre le livre"), message(long)],
                                                        time: paris)
        #expect(items.count == 3)
        #expect(items[1] == "Rendre le livre")
        #expect(items[2].count == 120)
        #expect(items[2].hasSuffix("…"))
    }

    @Test func arrivalSummaryListsWhatChanged() {
        let format = FrenchFormat(time: paris)
        let now = iso("2026-12-07T18:30:00+01:00")
        let events = [
            CalendarEvent(id: "1", title: "Yoga", start: iso("2026-12-07T19:00:00+01:00"), end: iso("2026-12-07T20:00:00+01:00"),
                          isAllDay: false, calendarId: "c"),
            CalendarEvent(id: "2", title: "Demain", start: iso("2026-12-08T09:00:00+01:00"), end: iso("2026-12-08T10:00:00+01:00"),
                          isAllDay: false, calendarId: "c"),
        ]
        let summary = ArrivalDepartureRules.arrivalSummary(
            now: now, leftAt: iso("2026-12-07T08:30:00+01:00"),
            messages: [message("Colis chez le voisin", createdAt: "2026-12-07T15:00:00+01:00"), message("Ancien")],
            events: events, format: format)
        #expect(summary.lines == ["1 message depuis ton départ : « Colis chez le voisin »", "À suivre : Yoga à 19:00"])
        let empty = ArrivalDepartureRules.arrivalSummary(now: now, leftAt: now, messages: [message("Ancien")], events: [],
                                                         format: format)
        #expect(empty.lines == ["Rien de neuf depuis ton départ."])
    }

    @Test func freshnessOfPresenceEvents() {
        let event = PresenceEvent(id: UUID(), kind: .arrive, source: .wifi, createdAt: iso("2026-12-07T18:00:00+01:00"))
        #expect(ArrivalDepartureRules.isFresh(event, now: iso("2026-12-07T18:15:00+01:00")))
        #expect(!ArrivalDepartureRules.isFresh(event, now: iso("2026-12-07T18:16:00+01:00")))
    }
}

struct AutomationMessagesTests {
    @Test func reminderAndChargeAlert() {
        let reminder = AutomationMessages.morningReminder(["Parapluie : il pleut", "Rendre le livre"])
        #expect(reminder.body == "- Parapluie : il pleut\n- Rendre le livre")
        let alert = AutomationMessages.chargeAlert(.plugUnreachable, percent: 85, plugName: "Prise chargeur")
        #expect(alert.body == "Prise chargeur ne répond pas : Totem ne peut plus gérer la charge. L'iPad est à 85\u{00A0}%.")
    }
}
