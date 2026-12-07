import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Note chaque toucher de la fenêtre, y compris dans les écrans présentés par-dessus
/// (`fullScreenCover` reste dans la même fenêtre). Le reconnaisseur échoue dès le premier
/// contact : il n'annule, ne retarde ni ne bloque aucun geste de l'app.
@MainActor
final class InteractionTracker {
    var onTouch: (() -> Void)?

    func installIfNeeded() {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        for window in windows where !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchObserver }) {
            let observer = TouchObserver { [weak self] in self?.onTouch?() }
            window.addGestureRecognizer(observer)
        }
    }
}

private final class TouchObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        handler()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
