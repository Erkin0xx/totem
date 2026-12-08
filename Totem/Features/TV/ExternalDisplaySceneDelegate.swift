import SwiftUI
import UIKit

/// Scène de l'écran externe : une fenêtre avec `ExternalDisplayView`. Réglage coupé, la fenêtre est masquée
/// et iOS rend la recopie de l'iPad.
@MainActor
final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private weak var services: AppServices?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene, let services = TotemAppDelegate.shared?.services else { return }
        self.services = services
        let host = UIHostingController(rootView: ExternalDisplayView().environment(services))
        host.view.backgroundColor = .black
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = host
        self.window = window
        services.externalDisplay.didConnect(size: windowScene.screen.bounds.size)
        followSetting()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        services?.externalDisplay.didDisconnect()
    }

    /// Montre ou masque la fenêtre selon le réglage, et se réabonne à chaque changement.
    private func followSetting() {
        guard let services, let window else { return }
        let isEnabled = withObservationTracking {
            services.settings.value.tv.isEnabled
        } onChange: { [weak self] in
            Task { @MainActor in self?.followSetting() }
        }
        // Jamais `makeKeyAndVisible` : la fenêtre clé doit rester celle de l'iPad.
        window.isHidden = !isEnabled
    }
}
