import Foundation
import Testing
@testable import Totem

struct HomeKitRulesTests {
    private func accessory(_ name: String, room: String? = "Salon", kind: HomeAccessoryKind = .sensor,
                           reachable: Bool = true, _ readings: [(HomeReadingKind, Double)] = []) -> HomeAccessory {
        HomeAccessory(id: name, name: name, room: room, kind: kind, isReachable: reachable,
                      readings: readings.map { HomeReading(kind: $0.0, value: $0.1) })
    }

    @Test func rawValuesAreReadTolerantly() {
        #expect(HomeKitRules.reading(.temperature, raw: NSNumber(value: 21.5))?.value == 21.5)
        #expect(HomeKitRules.reading(.humidity, raw: 48)?.value == 48)
        #expect(HomeKitRules.reading(.power, raw: true)?.value == 1)
        #expect(HomeKitRules.reading(.power, raw: NSNumber(value: false))?.value == 0)
        #expect(HomeKitRules.reading(.temperature, raw: "19,5")?.value == 19.5)
        #expect(HomeKitRules.reading(.battery, raw: Float(80))?.value == 80)
    }

    @Test func missingOrOutOfRangeValuesAreDropped() {
        #expect(HomeKitRules.reading(.temperature, raw: nil) == nil)
        #expect(HomeKitRules.reading(.temperature, raw: "chaud") == nil)
        #expect(HomeKitRules.reading(.temperature, raw: 250) == nil)
        #expect(HomeKitRules.reading(.humidity, raw: -3) == nil)
        #expect(HomeKitRules.reading(.airQuality, raw: 9) == nil)
        #expect(HomeKitRules.reading(.temperature, raw: Double.nan) == nil)
        #expect(HomeKitRules.reading(.power, raw: [1]) == nil)
    }

    @Test func readingsAreOrderedWithoutDuplicates() {
        let readings = [HomeReading(kind: .battery, value: 80), HomeReading(kind: .temperature, value: 20),
                        HomeReading(kind: .temperature, value: 25), HomeReading(kind: .humidity, value: 40)]
        #expect(HomeKitRules.normalized(readings).map(\.kind) == [.temperature, .humidity, .battery])
        #expect(HomeKitRules.normalized(readings).first?.value == 20)
    }

    @Test func mainKindPrefersThermostatThenOutletThenLight() {
        #expect(HomeKitRules.kind(among: [.sensor, .thermostat]) == .thermostat)
        #expect(HomeKitRules.kind(among: [.light, .outlet]) == .outlet)
        #expect(HomeKitRules.kind(among: [.sensor, .light]) == .light)
        #expect(HomeKitRules.kind(among: []) == .other)
    }

    @Test func summarySpeaksFrench() {
        let sensor = accessory("Capteur", [(.humidity, 47), (.temperature, 20.8), (.airQuality, 2), (.battery, 82)])
        #expect(HomeKitRules.summary(sensor) == "20,8\u{00A0}°C · 47\u{00A0}% · Air bon · pile 82\u{00A0}%")
        let thermostat = accessory("Thermostat", kind: .thermostat, [(.temperature, 19.6), (.targetTemperature, 20)])
        #expect(HomeKitRules.summary(thermostat) == "19,6\u{00A0}°C · consigne 20,0\u{00A0}°C")
        #expect(HomeKitRules.summary(accessory("Lampe", kind: .light, [(.power, 1)])) == "Allumée")
        #expect(HomeKitRules.summary(accessory("Prise", kind: .outlet, [(.power, 0)])) == "Arrêtée")
        #expect(HomeKitRules.summary(accessory("Porte", [(.contact, 1)])) == "Ouvert")
        #expect(HomeKitRules.summary(accessory("Couloir", [(.motion, 0), (.lowBattery, 0)])) == "Calme")
        #expect(HomeKitRules.summary(accessory("Pont", kind: .other)) == "Accessoire")
        #expect(HomeKitRules.summary(accessory("Prise", kind: .outlet, reachable: false, [(.power, 1)])) == "Injoignable")
    }

    @Test func attentionForUnreachableOrLowBattery() {
        #expect(HomeKitRules.needsAttention(accessory("A", reachable: false)))
        #expect(HomeKitRules.needsAttention(accessory("B", [(.lowBattery, 1)])))
        #expect(!HomeKitRules.needsAttention(accessory("C", [(.lowBattery, 0), (.battery, 90)])))
    }

    @Test func roomsAreSortedWithUnassignedLast() {
        let rooms = HomeKitRules.rooms([
            accessory("Zèbre", room: "Salon"), accessory("Pont", room: nil), accessory("abat-jour", room: "Salon"),
            accessory("Porte", room: "Entrée"), accessory("Vide", room: "  "),
        ])
        #expect(rooms.map(\.name) == ["Entrée", "Salon", HomeKitRules.unassignedRoom])
        #expect(rooms[1].accessories.map(\.name) == ["abat-jour", "Zèbre"])
        #expect(rooms[2].accessories.map(\.name).sorted() == ["Pont", "Vide"])
    }
}

@MainActor
struct HomeKitServiceTests {
    @Test func demoServiceServesAPlausibleHome() async {
        let service = DemoHomeKitService()
        await service.refresh()
        #expect(service.mode == .demo)
        #expect(service.status == .loaded)
        let accessories = service.snapshot?.accessories ?? []
        #expect(accessories.count >= 6)
        #expect(Set(accessories.map(\.id)).count == accessories.count)
        #expect(Set(accessories.map(\.kind)).isSuperset(of: [.sensor, .outlet, .thermostat]))
        #expect(accessories.contains { !$0.isReachable })
        #expect(accessories.contains { HomeKitRules.needsAttention($0) && $0.isReachable })
        for accessory in accessories {
            #expect(HomeKitRules.normalized(accessory.readings) == accessory.readings)
            for reading in accessory.readings {
                #expect(HomeKitRules.bounds(reading.kind).contains(reading.value))
            }
        }
    }

    @Test func liveReadingIsNeverReachedWithSideStore() {
        #expect(!HomeKitServiceFactory.isLiveAvailable)
        #expect(!AppServices.isLiveAvailable(.homeKit))
        let services = AppServices(environment: .preview())
        #expect(services.homeKit is DemoHomeKitService)
    }

    @Test func switchingToLiveKeepsTheDemo() async {
        let services = AppServices(environment: .preview())
        await services.setMode(.live, for: .homeKit)
        #expect(services.effectiveMode(for: .homeKit) == .demo)
        #expect(services.homeKit is DemoHomeKitService)
    }
}
