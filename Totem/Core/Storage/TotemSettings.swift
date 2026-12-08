import Foundation

struct StyleSettings: Codable, Equatable, Sendable {
    var themeId: String = "maison"
    /// Repli en aplat translucide : coupe le flou et les ombres des cartes si l'iPad rame.
    var flatGlass = false

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeId = c.value(.themeId, default: "maison")
        flatGlass = c.value(.flatGlass, default: false)
    }
}

struct DemoSettings: Codable, Equatable, Sendable {
    /// Mode choisi par domaine ; un domaine absent prend le mode par défaut de l'appareil.
    var modes: [String: ServiceMode] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        modes = c.value(.modes, default: [:])
    }

    func mode(for domain: ServiceDomain, default defaultMode: ServiceMode) -> ServiceMode {
        modes[domain.rawValue] ?? defaultMode
    }
}

/// Réglages non secrets, une section par domaine. Chaque section se décode de façon tolérante.
struct TotemSettings: Codable, Equatable, Sendable {
    var hue = HueSettings()
    var music = MusicSettings()
    var weather = WeatherSettings()
    var calendar = CalendarSettings()
    var bins = BinSettings()
    var kitchen = KitchenSettings()
    var supabase = SupabaseSettings()
    var energy = EnergySettings()
    var screens = ScreensSettings()
    var notifications = NotificationSettings()
    var automations = AutomationSettings()
    var trips = TripsSettings()
    var ambiance = AmbianceSettings()
    var work = WorkSettings()
    var admin = AdminSettings()
    var style = StyleSettings()
    var demo = DemoSettings()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hue = c.value(.hue, default: HueSettings())
        music = c.value(.music, default: MusicSettings())
        weather = c.value(.weather, default: WeatherSettings())
        calendar = c.value(.calendar, default: CalendarSettings())
        bins = c.value(.bins, default: BinSettings())
        kitchen = c.value(.kitchen, default: KitchenSettings())
        supabase = c.value(.supabase, default: SupabaseSettings())
        energy = c.value(.energy, default: EnergySettings())
        screens = c.value(.screens, default: ScreensSettings())
        notifications = c.value(.notifications, default: NotificationSettings())
        automations = c.value(.automations, default: AutomationSettings())
        trips = c.value(.trips, default: TripsSettings())
        ambiance = c.value(.ambiance, default: AmbianceSettings())
        work = c.value(.work, default: WorkSettings())
        admin = c.value(.admin, default: AdminSettings())
        style = c.value(.style, default: StyleSettings())
        demo = c.value(.demo, default: DemoSettings())
    }
}

@MainActor
@Observable
final class SettingsStore {
    private static let key = "settings"
    private let store: any LocalStore

    var value: TotemSettings {
        didSet {
            guard value != oldValue else { return }
            persist()
        }
    }

    init(store: any LocalStore) {
        self.store = store
        value = store.load(TotemSettings.self, key: Self.key) ?? TotemSettings()
    }

    private func persist() {
        do {
            try store.save(value, key: Self.key)
        } catch {
            Log.storage.error("Réglages non enregistrés : \(error.localizedDescription, privacy: .public)")
        }
    }
}
