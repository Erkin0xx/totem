import SwiftUI

extension View {
    /// En Debug, ouvre une page ou un écran passé en argument de lancement, pour les captures du simulateur :
    /// `-TotemPage weather`, `-TotemScreen settings`, `-TotemSettingsSection style`. Sans effet en Release.
    /// Voir aussi `DebugLaunch`.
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
        }
    }
}
#endif
