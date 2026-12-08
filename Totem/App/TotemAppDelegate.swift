import SwiftUI
import UIKit

/// Porte les services de l'app et la fenêtre de la télé.
///
/// Le délégué interne de SwiftUI ne relaie pas `configurationForConnecting` : la scène de l'écran externe
/// arrive sans délégué ni fenêtre. `ExternalDisplayHost` la repère par les notifications de scène et y pose
/// lui-même sa fenêtre.
@MainActor
final class TotemAppDelegate: NSObject, UIApplicationDelegate {
    let services: AppServices
    private var externalDisplay: ExternalDisplayHost?

    override init() {
        services = AppServices(environment: .live())
        super.init()
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let host = ExternalDisplayHost(services: services)
        externalDisplay = host
        host.start()
        return true
    }
}
