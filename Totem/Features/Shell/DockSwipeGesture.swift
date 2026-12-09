import SwiftUI
import UIKit

/// Glissement vers le haut depuis le bas de l'écran qui révèle le dock (décision 028, révision du point 6).
///
/// Un `UIPanGestureRecognizer` posé sur la vue racine de la fenêtre plutôt qu'un `DragGesture` sur une bande en bas :
/// la bande prendrait aussi les balayages horizontaux qui y commencent, sans pouvoir les rendre au défilement des
/// pages. Ici le recognizer ne reçoit que les touchers de la zone de départ (`DockSwipeRules.startsInZone`), ne
/// commence que vers le haut, et les défilements attendent qu'il échoue, ce qui arrive dès que le doigt part de côté.
/// Ailleurs, il ne voit rien : cartes, bande des jours et pages se comportent comme avant.
///
/// Les écrans plein écran (Réglages, Invité, Bonne nuit) sont présentés hors de la vue racine : il n'y reçoit rien.
struct DockSwipeGesture: UIViewRepresentable {
    let dock: DockController
    /// Faux quand le glissement ne peut pas agir (dock interdit ou épinglé, QR du Wi-Fi, écran noir). Passé à faux
    /// pendant un geste, celui-ci est annulé et le dock redescend.
    var isEnabled: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(dock: dock)
    }

    func makeUIView(context: Context) -> InstallView {
        let view = InstallView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: InstallView, context: Context) {
        context.coordinator.dock = dock
        context.coordinator.setEnabled(isEnabled)
    }

    static func dismantleUIView(_ view: InstallView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    /// Vue invisible qui pose le recognizer dès qu'elle entre dans une fenêtre.
    final class InstallView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) n'est pas pris en charge")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { coordinator?.install(near: self) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var dock: DockController
        private let pan = UIPanGestureRecognizer()
        private weak var root: UIView?

        init(dock: DockController) {
            self.dock = dock
            super.init()
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.addTarget(self, action: #selector(handle(_:)))
        }

        func install(near view: UIView) {
            guard root == nil, let rootView = view.window?.rootViewController?.view,
                  view.isDescendant(of: rootView) else { return }
            rootView.addGestureRecognizer(pan)
            root = rootView
        }

        func setEnabled(_ isEnabled: Bool) {
            if pan.isEnabled != isEnabled { pan.isEnabled = isEnabled }
        }

        func uninstall() {
            root?.removeGestureRecognizer(pan)
            root = nil
            dock.swipeEnded(opens: false)
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let translationY = pan.translation(in: view).y
            switch pan.state {
            case .began, .changed:
                dock.swipeMoved(progress: DockSwipeRules.progress(translationY: translationY))
            case .ended:
                let opens = DockSwipeRules.shouldOpen(translationY: translationY, velocityY: pan.velocity(in: view).y)
                dock.swipeEnded(opens: opens)
            case .cancelled, .failed:
                dock.swipeEnded(opens: false)
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard dock.acceptsSwipe, let view = gestureRecognizer.view else { return false }
            return DockSwipeRules.startsInZone(touch.location(in: view), in: view.bounds.size)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let translation = pan.translation(in: view)
            return DockSwipeRules.begins(translation: CGSize(width: translation.x, height: translation.y))
        }

        /// Les défilements (pages, bande des jours) attendent que le glissement du dock échoue, pour les seuls
        /// touchers qu'il a acceptés : un balayage de côté le fait échouer aussitôt et repart aux pages.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
