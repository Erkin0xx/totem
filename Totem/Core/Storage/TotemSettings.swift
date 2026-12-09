import Foundation

struct StyleSettings: Codable, Equatable, Sendable {
    var themeId: String = "maison"
    /// Verre des cartes : Automatique, Dépoli ou Aplat (repli si l'iPad rame).
    var glass: GlassChoice = .automatic

    init() {}

    private enum CodingKeys: String, CodingKey {
        case themeId, glass
        /// Ancien réglage booléen du repli en aplat, lu une dernière fois : `true` vaut Aplat.
        case flatGlass
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeId = c.value(.themeId, default: "maison")
        let legacyFlat = c.value(.flatGlass, default: false)
        glass = c.value(.glass, default: legacyFlat ? .flat : .automatic)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(themeId, forKey: .themeId)
        try c.encode(glass, forKey: .glass)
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
    /// Version des réglages enregistrés, pour les migrations uniques (`TotemSettingsMigration`). Des réglages neufs
    /// sont à la dernière version ; des réglages enregistrés sans version sont à 0.
    var version = TotemSettingsMigration.currentVersion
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
    var tv = TVSettings()
    var shortcuts = ShortcutSettings()
    var wakeAlarms = WakeAlarmSettings()
    var style = StyleSettings()
    var demo = DemoSettings()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.value(.version, default: 0)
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
        tv = c.value(.tv, default: TVSettings())
        shortcuts = c.value(.shortcuts, default: ShortcutSettings())
        wakeAlarms = c.value(.wakeAlarms, default: WakeAlarmSettings())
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

    /// La migration vient de couper la courbe de luminosité : le moteur remet une fois la luminosité du jour.
    @ObservationIgnored let migrationTurnedOffBrightnessCurve: Bool

    init(store: any LocalStore) {
        self.store = store
        let loaded = store.load(TotemSettings.self, key: Self.key)
        var settings = loaded ?? TotemSettings()
        let curveWasOn = settings.automations.screenBrightnessEnabled
        let migrated = TotemSettingsMigration.migrate(&settings)
        migrationTurnedOffBrightnessCurve = loaded != nil && curveWasOn && !settings.automations.screenBrightnessEnabled
        value = settings
        // `didSet` ne joue pas dans l'initialiseur : la migration s'enregistre ici, une seule fois.
        if loaded != nil, migrated { persist() }
    }

    private func persist() {
        do {
            try store.save(value, key: Self.key)
        } catch {
            Log.storage.error("Réglages non enregistrés : \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Migrations uniques des réglages enregistrés, appliquées au chargement, dans l'ordre des versions.
enum TotemSettingsMigration {
    static let currentVersion = 1

    /// Vrai si les réglages ont changé.
    @discardableResult
    static func migrate(_ settings: inout TotemSettings) -> Bool {
        let before = settings
        if settings.version < 1 {
            // Décision 027 : la luminosité qui suit le soleil est coupée par défaut, et coupée une fois sur l'iPad
            // déjà installé, où elle était allumée par défaut. Rallumée ensuite à la main, elle le reste.
            settings.automations.screenBrightnessEnabled = false
        }
        settings.version = max(settings.version, currentVersion)
        return settings != before
    }
}
