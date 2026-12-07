import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Note chaque toucher de la fenêtre, y compris dans les écrans présentés par-dessus
/// (`fullScreenCover` reste dans la même fenêtre). Le reconnaisseur échoue dès le premier
/// contact : il n'annule, ne retarde ni ne bloque aucun geste de l'app.
///
/// La frappe compte aussi : un clavier externe ne touche pas l'écran, et une longue saisie au
/// clavier logiciel ne doit pas laisser la veille s'ouvrir sous les doigts.
@MainActor
final class InteractionTracker: NSObject {
    var onTouch: (() -> Void)?
    private var observesTyping = false

    func installIfNeeded() {
        observeTypingIfNeeded()
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        for window in windows where !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchObserver }) {
            let observer = TouchObserver { [weak self] in self?.onTouch?() }
            window.addGestureRecognizer(observer)
        }
    }

    /// Observation par sélecteur : NotificationCenter la retire seul quand le traqueur disparaît.
    private func observeTypingIfNeeded() {
        guard !observesTyping else { return }
        observesTyping = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(textDidChange), name: UITextField.textDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(textDidChange), name: UITextView.textDidChangeNotification, object: nil)
    }

    @objc private func textDidChange(_ notification: Notification) {
        onTouch?()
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
