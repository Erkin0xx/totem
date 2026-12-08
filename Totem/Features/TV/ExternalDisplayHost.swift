import SwiftUI
import UIKit

/// Pose la vue de Totem sur la scène de l'écran externe (recopie AirPlay vers l'Apple TV, iOS 16 et plus :
/// rôle `windowExternalDisplayNonInteractive`). Réglage coupé, aucune fenêtre n'existe : iOS garde la recopie de l'iPad.
@MainActor
final class ExternalDisplayHost {
    private let services: AppServices
    private weak var scene: UIWindowScene?
    private var window: UIWindow?
    private var observers: [NSObjectProtocol] = []

    init(services: AppServices) {
        self.services = services
    }

    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { [weak self] note in
            let scene = note.object as? UIWindowScene
            MainActor.assumeIsolated { self?.connect(scene) }
        })
        observers.append(center.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { [weak self] note in
            let scene = note.object as? UIScene
            MainActor.assumeIsolated { self?.disconnect(scene) }
        })
        for scene in UIApplication.shared.connectedScenes {
            connect(scene as? UIWindowScene)
        }
        followSetting()
    }

    private func connect(_ scene: UIWindowScene?) {
        guard let scene, scene.session.role == .windowExternalDisplayNonInteractive, scene !== self.scene else { return }
        self.scene = scene
        services.externalDisplay.didConnect(size: scene.screen.bounds.size)
        updateWindow()
    }

    private func disconnect(_ scene: UIScene?) {
        guard let scene, scene === self.scene else { return }
        self.scene = nil
        updateWindow()
        services.externalDisplay.didDisconnect()
    }

    /// Crée la fenêtre quand un écran est relié et le réglage actif, la libère sinon.
    private func updateWindow() {
        let isEnabled = services.settings.value.tv.isEnabled
        if let scene, isEnabled {
            guard window == nil else { return }
            let host = UIHostingController(rootView: ExternalDisplayView().environment(services))
            host.view.backgroundColor = .black
            let window = UIWindow(windowScene: scene)
            window.rootViewController = host
            // Jamais `makeKeyAndVisible` : la fenêtre clé doit rester celle de l'iPad.
            window.isHidden = false
            self.window = window
            Log.app.info("Vue de la télé posée")
        } else if let window {
            Self.release(window)
            self.window = nil
            Log.app.info("Vue de la télé retirée, fenêtres restantes sur la scène : \(self.scene?.windows.count ?? 0)")
        }
        services.externalDisplay.hasWindow = window != nil
    }

    /// La scène garde ses fenêtres tant qu'on ne les détache pas : sans cela, la vue et sa TimelineView
    /// restent en mémoire à chaque coupure du réglage.
    static func release(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        window.windowScene = nil
    }

    private func followSetting() {
        _ = withObservationTracking {
            services.settings.value.tv.isEnabled
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateWindow()
                self?.followSetting()
            }
        }
    }
}
