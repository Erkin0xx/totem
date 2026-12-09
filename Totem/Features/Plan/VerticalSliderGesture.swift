import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Glissement du grand curseur vertical du Plan, posé en UIKit plutôt qu'en `DragGesture`, comme le glissement du
/// dock (`DockSwipeGesture`) : un `DragGesture` sur le curseur prend tout geste qui y commence et le défilement des
/// pages ne le reçoit jamais (vérifié au simulateur). Ici le recognizer reste en attente tant que l'axe n'est pas
/// décidé (`VerticalSliderDrag.axis(for:)`) : vertical, il commence ; horizontal, il échoue, et les défilements, qui
/// attendent son échec, prennent le balayage depuis le début du doigt, sans course morte.
struct VerticalSliderGesture: UIViewRepresentable {
    /// Translation cumulée depuis le toucher, une fois le geste reconnu vertical.
    let onChanged: @MainActor (CGSize) -> Void
    /// Fin ou annulation (page tournée, écran présenté, bouton d'accueil).
    let onEnded: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let recognizer = AxisDecidingDrag(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        recognizer.delegate = context.coordinator
        view.addGestureRecognizer(recognizer)
        context.coordinator.update(self)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.update(self)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var onChanged: @MainActor (CGSize) -> Void = { _ in }
        private var onEnded: @MainActor () -> Void = {}

        func update(_ gesture: VerticalSliderGesture) {
            onChanged = gesture.onChanged
            onEnded = gesture.onEnded
        }

        @objc func handle(_ recognizer: AxisDecidingDrag) {
            switch recognizer.state {
            case .began, .changed: onChanged(recognizer.translation)
            case .ended, .cancelled, .failed: onEnded()
            default: break
            }
        }

        /// Les défilements (pages) attendent que le curseur renonce : il le fait dès que le geste part de côté.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

/// Un doigt : en attente jusqu'à la décision d'axe, puis commence (vertical) ou échoue (horizontal).
final class AxisDecidingDrag: UIGestureRecognizer {
    private var start: CGPoint?
    private(set) var translation = CGSize.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard start == nil, touches.count == 1, let touch = touches.first else {
            if state == .possible { state = .failed } else { state = .cancelled }
            return
        }
        start = touch.location(in: view?.window)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let start, let point = touches.first?.location(in: view?.window) else { return }
        translation = CGSize(width: point.x - start.x, height: point.y - start.y)
        switch state {
        case .possible:
            switch VerticalSliderDrag.axis(for: translation) {
            case .vertical: state = .began
            case .horizontal: state = .failed
            case .undecided: break
            }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        start = nil
        translation = .zero
    }
}
