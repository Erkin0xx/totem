import SwiftUI

extension View {
    /// En Debug, ouvre une page ou un écran passé en argument de lancement, pour les captures du simulateur :
    /// `-TotemPage weather`, `-TotemScreen settings` (ou `energy`, `shopping`, `goodNight`),
    /// `-TotemSettingsSection style`, `-TotemPlanPlacing YES`. Sans effet en Release.
    /// L'heure murale se change avec `-TotemTimeZone` (voir `ServiceEnvironment.live()`).
    func debugLaunchRoute() -> some View {
        #if DEBUG
        modifier(DebugLaunchRoute())
        #else
        self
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
            switch defaults.string(forKey: "TotemScreen") {
            case "settings": services.router.present(.settings)
            case "energy": services.router.present(.energy)
            case "shopping": services.router.present(.shopping)
            case "goodNight": try? await services.house.activateMode(.goodNight)
            default: break
            }
        }
    }
}
#endif
