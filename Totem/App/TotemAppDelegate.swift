import SwiftUI
import UIKit

/// Porte les services de l'app et oriente l'écran externe vers sa propre scène.
///
/// Les services vivent ici plutôt que dans `TotemApp` : UIKit crée le délégué de la scène de la télé
/// sans paramètre, et c'est par ce délégué d'app qu'il retrouve les mêmes services que l'iPad.
@MainActor
final class TotemAppDelegate: NSObject, UIApplicationDelegate {
    private(set) static weak var shared: TotemAppDelegate?
    let services: AppServices

    override init() {
        services = AppServices(environment: .live())
        super.init()
        Self.shared = self
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        // Sans délégué propre, SwiftUI garde la scène de l'iPad ; la télé reçoit une scène non interactive
        // (iOS 16 et plus) au lieu de recopier l'iPad.
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            configuration.delegateClass = ExternalDisplaySceneDelegate.self
        }
        return configuration
    }
}
