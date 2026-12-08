import Foundation

/// Nature d'un accessoire de la maison, d'après ses services HomeKit.
enum HomeAccessoryKind: String, Codable, Sendable, CaseIterable {
    case thermostat, outlet, light, sensor, other

    var label: String {
        switch self {
        case .thermostat: "Thermostat"
        case .outlet: "Prise"
        case .light: "Lampe"
        case .sensor: "Capteur"
        case .other: "Accessoire"
        }
    }

    var systemImage: String {
        switch self {
        case .thermostat: "thermometer.medium"
        case .outlet: "poweroutlet.type.f"
        case .light: "lightbulb"
        case .sensor: "sensor"
        case .other: "square.grid.2x2"
        }
    }
}

/// Grandeur lue sur un accessoire. Totem lit, il n'écrit jamais.
enum HomeReadingKind: String, Codable, Sendable, CaseIterable {
    case temperature, targetTemperature, humidity, carbonDioxide, airQuality, power, contact, motion, battery, lowBattery
}

struct HomeReading: Hashable, Sendable {
    var kind: HomeReadingKind
    var value: Double
}

struct HomeAccessory: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var room: String?
    var kind: HomeAccessoryKind
    var isReachable: Bool
    var readings: [HomeReading]
}

/// Accessoires d'une maison de l'app Maison, regroupés par pièce pour l'affichage.
struct HomeRoomGroup: Identifiable, Hashable, Sendable {
    var name: String
    var accessories: [HomeAccessory]

    var id: String { name }
}

struct HomeKitSnapshot: Hashable, Sendable {
    var homeName: String?
    var accessories: [HomeAccessory]
}
