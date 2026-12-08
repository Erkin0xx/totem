import SwiftUI

extension View {
    /// En Debug, ouvre une page ou un écran passé en argument de lancement, pour les captures du simulateur :
    /// `-TotemPage weather`, `-TotemScreen settings`, `-TotemSettingsSection style`. Sans effet en Release.
    /// Voir aussi `DebugLaunch`.
    /// L'heure murale se change avec `-TotemTimeZone` (voir `ServiceEnvironment.live()`).
    func debugLaunchRoute() -> some View {
        #if DEBUG
        modifier(DebugLaunchRoute())
        #else
        self
        #endif
    }
}

/// Fenêtres ouvertes au lancement en Debug, pour les captures : `-TotemWifiQR YES` (QR du Wi-Fi),
/// `-TotemFoldedSheet YES` (feuille des cartes repliées de l'accueil, dès qu'une carte est repliée).
/// Voir aussi `-TotemModeAfter` dans `DebugLaunchRoute`.
enum DebugLaunch {
    static var opensWifiQR: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemWifiQR")
        #else
        false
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
    static var initialSection: SettingsSection {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemSettingsSection").flatMap(SettingsSection.init(rawValue:)) ?? .status
        #else
        .status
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
private struct DebugLaunchRoute: ViewModifier {
    @Environment(AppServices.self) private var services

    func body(content: Content) -> some View {
        content.task {
            let defaults = UserDefaults.standard
            if let page = defaults.string(forKey: "TotemPage").flatMap(Page.init(rawValue:)) {
                services.router.page = page
            }
            if defaults.string(forKey: "TotemScreen") == "settings" {
                services.router.present(.settings)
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
