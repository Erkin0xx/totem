import Foundation
import HomeKit

/// Lecture de la maison de l'app Maison par HomeKit. Jamais construit tant que
/// `HomeKitServiceFactory.isLiveAvailable` est faux (décision 018) ; non vérifié sur appareil.
///
/// Lecture seule : aucune écriture de caractéristique, aucune scène, aucune automatisation.
@MainActor
@Observable
final class LiveHomeKitService: NSObject, HomeKitService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var status = FetchStatus.idle
    private(set) var snapshot: HomeKitSnapshot?

    /// Créé à la première lecture : sa création déclenche la demande d'accès à la maison.
    @ObservationIgnored private var manager: HMHomeManager?
    @ObservationIgnored private var isReloadScheduled = false

    func refresh() async {
        guard let manager else {
            status = .loading
            let manager = HMHomeManager()
            manager.delegate = self
            self.manager = manager
            // La liste arrive par `homeManagerDidUpdateHomes`.
            return
        }
        reload(manager, readValues: true)
    }

    private func reload(_ manager: HMHomeManager, readValues: Bool) {
        let authorization = manager.authorizationStatus
        if authorization.contains(.determined), !authorization.contains(.authorized) {
            health = .unavailable("Accès à la maison refusé dans Réglages > Confidentialité > Domicile.")
            status = .failed("Accès refusé")
            snapshot = nil
            return
        }
        guard let home = manager.homes.first else {
            health = .notConfigured("Aucune maison dans l'app Maison.")
            status = .loaded
            snapshot = HomeKitSnapshot(homeName: nil, accessories: [])
            return
        }
        snapshot = HomeKitSnapshot(homeName: home.name, accessories: home.accessories.map(Self.accessory))
        health = .ok
        status = .loaded
        Log.homeKit.info("Maison relue : \(home.accessories.count) accessoires")
        if readValues { requestValues(of: home) }
    }

    /// Demande une lecture fraîche des caractéristiques suivies ; la liste est refaite une fois toutes les réponses reçues
    /// ou presque (regroupées sur une demi-seconde).
    private func requestValues(of home: HMHome) {
        for accessory in home.accessories where accessory.isReachable {
            for service in accessory.services {
                for characteristic in service.characteristics
                where Self.readingKind(characteristic.characteristicType) != nil
                    && characteristic.properties.contains(HMCharacteristicPropertyReadable) {
                    // @Sendable : HomeKit rappelle sur sa propre file, pas forcément la principale.
                    characteristic.readValue { @Sendable [weak self] _ in
                        Task { @MainActor in self?.scheduleReload() }
                    }
                }
            }
        }
    }

    private func scheduleReload() {
        guard !isReloadScheduled else { return }
        isReloadScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self else { return }
            isReloadScheduled = false
            if let manager { reload(manager, readValues: false) }
        }
    }

    private static func accessory(_ accessory: HMAccessory) -> HomeAccessory {
        var readings: [HomeReading] = []
        var kinds: [HomeAccessoryKind] = []
        for service in accessory.services {
            if let kind = accessoryKind(service.serviceType) { kinds.append(kind) }
            for characteristic in service.characteristics {
                guard let kind = readingKind(characteristic.characteristicType),
                      let reading = HomeKitRules.reading(kind, raw: characteristic.value) else { continue }
                readings.append(reading)
            }
        }
        return HomeAccessory(id: accessory.uniqueIdentifier.uuidString, name: accessory.name, room: accessory.room?.name,
                             kind: HomeKitRules.kind(among: kinds), isReachable: accessory.isReachable,
                             readings: HomeKitRules.normalized(readings))
    }

    private static func accessoryKind(_ serviceType: String) -> HomeAccessoryKind? {
        switch serviceType {
        case HMServiceTypeThermostat, HMServiceTypeHeaterCooler: .thermostat
        case HMServiceTypeOutlet, HMServiceTypeSwitch: .outlet
        case HMServiceTypeLightbulb: .light
        case HMServiceTypeTemperatureSensor, HMServiceTypeHumiditySensor, HMServiceTypeContactSensor,
             HMServiceTypeMotionSensor, HMServiceTypeAirQualitySensor, HMServiceTypeCarbonDioxideSensor,
             HMServiceTypeOccupancySensor, HMServiceTypeLeakSensor, HMServiceTypeSmokeSensor:
            .sensor
        default: nil
        }
    }

    private static func readingKind(_ characteristicType: String) -> HomeReadingKind? {
        switch characteristicType {
        case HMCharacteristicTypeCurrentTemperature: .temperature
        case HMCharacteristicTypeTargetTemperature: .targetTemperature
        case HMCharacteristicTypeCurrentRelativeHumidity: .humidity
        case HMCharacteristicTypeCarbonDioxideLevel: .carbonDioxide
        case HMCharacteristicTypeAirQuality: .airQuality
        case HMCharacteristicTypePowerState: .power
        case HMCharacteristicTypeContactState: .contact
        case HMCharacteristicTypeMotionDetected: .motion
        case HMCharacteristicTypeBatteryLevel: .battery
        case HMCharacteristicTypeStatusLowBattery: .lowBattery
        default: nil
        }
    }
}

extension LiveHomeKitService: HMHomeManagerDelegate {
    nonisolated func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        Task { @MainActor [weak self] in
            guard let self, let manager = self.manager else { return }
            reload(manager, readValues: true)
        }
    }

    nonisolated func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        Task { @MainActor [weak self] in
            guard let self, let manager = self.manager else { return }
            reload(manager, readValues: false)
        }
    }
}
