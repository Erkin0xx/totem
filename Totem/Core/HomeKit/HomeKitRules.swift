import Foundation

/// Lecture et mise en forme des accessoires HomeKit, sans le framework : testable hors de l'iPad.
enum HomeKitRules {
    static let unassignedRoom = "Sans pièce"

    /// Ordre d'affichage des grandeurs d'un accessoire.
    static let readingOrder: [HomeReadingKind] = [
        .temperature, .targetTemperature, .humidity, .carbonDioxide, .airQuality, .power, .contact, .motion, .battery, .lowBattery,
    ]

    /// Valeur brute d'une caractéristique (NSNumber, booléen, entier, texte numérique) ramenée à un nombre,
    /// ou rien si elle est absente, illisible ou hors des bornes de la grandeur.
    static func reading(_ kind: HomeReadingKind, raw: Any?) -> HomeReading? {
        let number: Double? = switch raw {
        case let value as Bool: value ? 1 : 0
        case let value as Int: Double(value)
        case let value as Double: value
        case let value as Float: Double(value)
        case let value as NSNumber: value.doubleValue
        case let value as String: Double(value.replacingOccurrences(of: ",", with: "."))
        default: nil
        }
        guard let number, number.isFinite, bounds(kind).contains(number) else { return nil }
        return HomeReading(kind: kind, value: number)
    }

    static func bounds(_ kind: HomeReadingKind) -> ClosedRange<Double> {
        switch kind {
        case .temperature, .targetTemperature: -50...100
        case .humidity, .battery: 0...100
        case .carbonDioxide: 0...100_000
        // 0 : inconnue, 1 : excellente à 5 : mauvaise (HMCharacteristicValueAirQuality).
        case .airQuality: 0...5
        case .power, .contact, .motion, .lowBattery: 0...1
        }
    }

    /// Une grandeur par nature, dans l'ordre d'affichage : un capteur double ne répète pas sa température.
    static func normalized(_ readings: [HomeReading]) -> [HomeReading] {
        var seen = Set<HomeReadingKind>()
        let unique = readings.filter { seen.insert($0.kind).inserted }
        return unique.sorted { order($0.kind) < order($1.kind) }
    }

    /// Nature principale d'un accessoire qui porte plusieurs services (un thermostat a aussi un capteur).
    static func kind(among kinds: [HomeAccessoryKind]) -> HomeAccessoryKind {
        for candidate in [HomeAccessoryKind.thermostat, .outlet, .light, .sensor] where kinds.contains(candidate) {
            return candidate
        }
        return .other
    }

    /// Pièces triées par nom, « Sans pièce » à la fin ; accessoires triés par nom.
    static func rooms(_ accessories: [HomeAccessory]) -> [HomeRoomGroup] {
        let grouped = Dictionary(grouping: accessories) { $0.room?.nonEmptyTrimmed ?? unassignedRoom }
        return grouped
            .map { HomeRoomGroup(name: $0.key, accessories: $0.value.sorted { precedes($0.name, $1.name) }) }
            .sorted { lhs, rhs in
                if (lhs.name == unassignedRoom) != (rhs.name == unassignedRoom) { return rhs.name == unassignedRoom }
                return precedes(lhs.name, rhs.name)
            }
    }

    /// « 20,8 °C · 47 % · Air bon », « Injoignable », ou la nature de l'accessoire s'il ne dit rien.
    static func summary(_ accessory: HomeAccessory) -> String {
        guard accessory.isReachable else { return "Injoignable" }
        let parts = normalized(accessory.readings).compactMap { text($0, kind: accessory.kind) }
        return parts.isEmpty ? accessory.kind.label : parts.joined(separator: " · ")
    }

    /// Texte d'une grandeur ; rien pour ce qui ne mérite pas d'être dit (pile correcte, qualité d'air inconnue).
    static func text(_ reading: HomeReading, kind: HomeAccessoryKind) -> String? {
        let format = FrenchFormat.paris
        let isOn = reading.value >= 0.5
        switch reading.kind {
        case .temperature:
            return "\(format.decimal(reading.value))\u{00A0}°C"
        case .targetTemperature:
            return "consigne \(format.decimal(reading.value))\u{00A0}°C"
        case .humidity:
            return format.percent(reading.value)
        case .carbonDioxide:
            return "CO₂ \(Int(reading.value.rounded()))\u{00A0}ppm"
        case .airQuality:
            let labels = ["", "Air excellent", "Air bon", "Air moyen", "Air médiocre", "Air mauvais"]
            let index = Int(reading.value.rounded())
            return labels.indices.contains(index) ? labels[index].nonEmptyTrimmed : nil
        case .power:
            if kind == .light { return isOn ? "Allumée" : "Éteinte" }
            return isOn ? "En marche" : "Arrêtée"
        case .contact:
            // HMCharacteristicValueContactState : 0 contact détecté (fermé), 1 contact rompu (ouvert).
            return isOn ? "Ouvert" : "Fermé"
        case .motion:
            return isOn ? "Mouvement" : "Calme"
        case .battery:
            return "pile \(format.percent(reading.value))"
        case .lowBattery:
            return isOn ? "Pile faible" : nil
        }
    }

    /// Un accessoire qui demande un regard : injoignable ou pile faible.
    static func needsAttention(_ accessory: HomeAccessory) -> Bool {
        !accessory.isReachable || accessory.readings.contains { $0.kind == .lowBattery && $0.value >= 0.5 }
    }

    private static func order(_ kind: HomeReadingKind) -> Int {
        readingOrder.firstIndex(of: kind) ?? readingOrder.count
    }

    private static func precedes(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: Locale(identifier: "fr_FR")) == .orderedAscending
    }
}
