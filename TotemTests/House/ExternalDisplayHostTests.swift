import Testing
import UIKit
@testable import Totem

@MainActor
struct ExternalDisplayHostTests {
    /// La scène de l'app hôte des tests sert de banc : celle de la télé n'existe pas hors d'un écran externe.
    @Test func releasedWindowLeavesItsScene() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for _ in 0..<2 {
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIViewController()
            window.isHidden = false
            #expect(scene.windows.contains { $0 === window })

            ExternalDisplayHost.release(window)
            #expect(!scene.windows.contains { $0 === window })
            #expect(window.rootViewController == nil)
            #expect(window.isHidden)
        }
    }
}
