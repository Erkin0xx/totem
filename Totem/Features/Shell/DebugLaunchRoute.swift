import SwiftUI

extension View {
    /// En Debug, ouvre une page ou un écran passé en argument de lancement, pour les captures du simulateur :
    /// `-TotemPage weather`, `-TotemScreen settings` (ou `energy`, `shopping`, `goodNight`, `guest`, `wakeAlarms`,
    /// `fireplace`, `cooking` sur la recette la plus récente),
    /// `-TotemSettingsSection display` (entrée ou sous-page des Réglages), `-TotemPlanPlacing YES`. Sans effet en Release.
    /// Voir aussi `DebugLaunch`.
    /// L'heure murale se change avec `-TotemTimeZone` (voir `ServiceEnvironment.live()`).
    /// Accueil : `-TotemAgendaFormat day` ou `week` (format de l'agenda), `-TotemDemoRooms 5` (démo à cinq pièces,
    /// voir `ServiceEnvironment.live()`), `-TotemLightsMode 1` (premier mode lancé, voir `HomeLightsSection`).
    func debugLaunchRoute() -> some View {
        #if DEBUG
        modifier(DebugLaunchRoute())
        #else
        self
        #endif
    }
}

/// Fenêtres ouvertes au lancement en Debug, pour les captures : `-TotemWifiQR YES` (QR du Wi-Fi),
/// `-TotemFoldedSheet YES` (feuille des cartes repliées de l'accueil, dès qu'une carte est repliée),
/// `-TotemGuestExit YES` (sortie du mode Invité), `-TotemDock visible` ou `hidden` (dock montré ou caché). `-TotemGuestCode 1234` pose un code de sortie de démo
/// (`DebugSecretOverlay`).
/// Voir aussi `-TotemModeAfter` dans `DebugLaunchRoute`.
enum DebugLaunch {
    static var opensWifiQR: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemWifiQR")
        #else
        false
        #endif
    }

    /// `-TotemGuestExit YES` : l'écran Invité s'ouvre avec la fenêtre de sortie et son clavier.
    static var opensGuestExit: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemGuestExit")
        #else
        false
        #endif
    }

    /// `-TotemDemoShortcuts YES` : Réglages, iPhone, Raccourcis montre des liens factices, sans les enregistrer.
    static var demoShortcuts: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemDemoShortcuts")
        #else
        false
        #endif
    }

    /// `-TotemShortcutQR mot` : Réglages, iPhone, Raccourcis s'ouvre sur le QR de ce raccourci en grand, s'il a un lien.
    static var shortcutQR: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemShortcutQR")
        #else
        nil
        #endif
    }

    /// `-TotemWakeStatus RTT` : le jour des réveils de demain porte ce statut (RTT, CP, JTT, Limoges), quel que soit
    /// l'agenda, pour capturer l'écran un jour sans réveil.
    static var wakeStatus: DayStatusKind? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemWakeStatus").flatMap(DayStatusKind.init(rawValue:))
        #else
        nil
        #endif
    }

    /// `-TotemSettingsWifiQR YES` : Réglages, Invités ouvre le QR en grand, si un réseau est réglé.
    static var opensSettingsWifiQR: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemSettingsWifiQR")
        #else
        false
        #endif
    }

    /// Dock au lancement : `-TotemDock visible` le montre et l'empêche de se cacher. `-TotemDock hidden` est
    /// l'état normal (caché jusqu'au toucher de la poignée), gardé pour les scripts de capture.
    enum DockLaunch: String {
        case visible, hidden
    }

    static var dock: DockLaunch? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemDock").flatMap(DockLaunch.init(rawValue:))
        #else
        nil
        #endif
    }

    static var opensFoldedSheet: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemFoldedSheet")
        #else
        false
        #endif
    }
}

extension SettingsView {
    /// `-TotemSettingsSection display` ouvre une entrée, `-TotemSettingsSection iPhoneShortcuts` une sous-page (avec
    /// son entrée) ; les anciens noms (`style`, `guestMode`, `demo`...) mènent à l'entrée qui les a repris.
    static var initialRoute: SettingsRoute {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemSettingsSection").flatMap(SettingsRoute.init(name:)) ?? SettingsRoute(.status)
        #else
        SettingsRoute(.status)
        #endif
    }
}

extension WeatherTab {
    /// En Debug, `-TotemWeatherTab radar` ouvre la page Météo sur le radar.
    static var initial: WeatherTab {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemWeatherTab").flatMap(WeatherTab.init(rawValue:)) ?? .forecast
        #else
        .forecast
        #endif
    }
}

#if DEBUG
extension ShortcutSettings {
    /// Liens factices (identifiants en zéros) sur les cinq premiers raccourcis, jamais de vrais liens.
    static var debugDemo: ShortcutSettings {
        var settings = ShortcutSettings()
        for (index, shortcut) in ShortcutCatalog.all.prefix(5).enumerated() {
            settings.setLink("https://www.icloud.com/shortcuts/" + String(repeating: "0", count: 31) + String(index + 1),
                             for: shortcut.id)
        }
        return settings
    }
}

private struct DebugLaunchRoute: ViewModifier {
    @Environment(AppServices.self) private var services

    func body(content: Content) -> some View {
        content.task {
            let defaults = UserDefaults.standard
            // `-TotemDemoWakeAlarms YES` : en démo seulement, déclare les alarmes d'exemple dans les réglages vides,
            // pour capturer la section Réveils remplie.
            if defaults.bool(forKey: "TotemDemoWakeAlarms"), services.supabase.wakeAlarms.mode == .demo,
               services.settings.value.wakeAlarms.isEmpty {
                services.settings.value.wakeAlarms = .demo
            }
            // `-TotemGuestWifiSSID Maison-Invites` : réseau des invités de démo, posé seulement s'il n'y en a pas.
            if let ssid = defaults.string(forKey: "TotemGuestWifiSSID"), !ssid.isEmpty,
               services.settings.value.screens.guestWifiSSID.isEmpty {
                services.settings.value.screens.guestWifiSSID = ssid
            }
            if let format = defaults.string(forKey: "TotemAgendaFormat").flatMap(HomeAgendaFormat.init(rawValue:)) {
                services.settings.value.calendar.homeFormat = format
            }
            if let page = defaults.string(forKey: "TotemPage").flatMap(Page.init(rawValue:)) {
                services.router.page = page
            }
            // `-TotemDockTo sport` : 6 s après le lancement, va à la page comme un toucher dans le dock, pour
            // capturer le défilement en cours (`-TotemDockTo` puis une capture vers 6,2 s).
            if let page = defaults.string(forKey: "TotemDockTo").flatMap(Page.init(rawValue:)) {
                Task {
                    try? await Task.sleep(for: .seconds(6))
                    services.router.page = page
                }
            }
            switch defaults.string(forKey: "TotemScreen") {
            case "settings": services.router.present(.settings)
            case "energy": services.router.present(.energy)
            case "shopping": services.router.present(.shopping)
            case "wakeAlarms": services.router.present(.wakeAlarms)
            case "fireplace": services.router.present(.fireplace)
            case "cooking":
                // Les recettes de démo arrivent au démarrage du service : quelques secondes au plus.
                for _ in 0..<20 where services.supabase.recipes.recipes.isEmpty {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                if let recipe = services.supabase.recipes.recipes.first { services.router.present(.cooking(recipe.id)) }
            case "goodNight": try? await services.house.activateMode(.goodNight)
            // Avec `-TotemGuestCode 1234` : sans code, ouvre les Réglages sur la section Mode invité.
            case "guest": await GuestModeHandler.activateOrAskForCode(services)
            default: break
            }
            // `-TotemModeAfter invite` : le mode s'active 12 s après le lancement, comme s'il venait de l'iPhone,
            // pour vérifier qu'il passe par-dessus une feuille ouverte (`-TotemFoldedSheet YES`).
            if let mode = defaults.string(forKey: "TotemModeAfter").flatMap(HouseMode.init(rawValue:)) {
                try? await Task.sleep(for: .seconds(12))
                do {
                    try await services.house.activateMode(mode)
                } catch {
                    Log.app.error("Mode \(mode.rawValue, privacy: .public) refusé : \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }
}
#endif
