import Foundation

/// Accessoires de l'app Maison, en lecture seule : aucune commande, aucune action automatique.
@MainActor
protocol HomeKitService: TotemService {
    var snapshot: HomeKitSnapshot? { get }
    var status: FetchStatus { get }

    /// Relit les accessoires et leurs états. Appelé quand la liste des Réglages est regardée.
    func refresh() async
}

/// Démo : une maison plausible, avec un accessoire injoignable et une pile faible.
@MainActor
@Observable
final class DemoHomeKitService: HomeKitService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let status = FetchStatus.loaded
    let snapshot: HomeKitSnapshot? = DemoHomeKitService.sample

    func refresh() async {}

    nonisolated static let sample = HomeKitSnapshot(homeName: "Maison", accessories: [
        accessory("Capteur du salon", room: "Salon", kind: .sensor,
                  [(.temperature, 20.8), (.humidity, 47), (.airQuality, 2), (.battery, 82)]),
        accessory("Thermostat", room: "Salon", kind: .thermostat, [(.temperature, 19.6), (.targetTemperature, 20)]),
        accessory("Lampadaire", room: "Salon", kind: .light, [(.power, 1)]),
        accessory("Prise du lave-linge", room: "Cuisine", kind: .outlet, [(.power, 1)]),
        accessory("Prise du sapin", room: "Salon", kind: .outlet, [(.power, 0)], reachable: false),
        accessory("Capteur de la chambre", room: "Chambre", kind: .sensor, [(.temperature, 18.2), (.humidity, 52)]),
        accessory("Porte d'entrée", room: "Entrée", kind: .sensor, [(.contact, 0), (.battery, 64)]),
        accessory("Détecteur du couloir", room: "Entrée", kind: .sensor, [(.motion, 0), (.battery, 9), (.lowBattery, 1)]),
        accessory("Pont Hue", room: nil, kind: .other, []),
    ])

    private nonisolated static func accessory(_ name: String, room: String?, kind: HomeAccessoryKind,
                                              _ readings: [(HomeReadingKind, Double)], reachable: Bool = true) -> HomeAccessory {
        HomeAccessory(id: "demo-\(name)", name: name, room: room, kind: kind, isReachable: reachable,
                      readings: readings.map { HomeReading(kind: $0.0, value: $0.1) })
    }
}

enum HomeKitServiceFactory {
    /// SideStore ne pose pas `com.apple.developer.homekit` avec un compte gratuit (décision 018) :
    /// sans l'entitlement, la lecture réelle échouerait. `LiveHomeKitService` est prêt pour le jour où ce sera possible.
    static let isLiveAvailable = false

    @MainActor
    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any HomeKitService {
        switch mode {
        case .demo: DemoHomeKitService()
        case .live: LiveHomeKitService()
        }
    }
}
