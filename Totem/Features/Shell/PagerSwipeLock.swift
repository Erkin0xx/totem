import SwiftUI
import UIKit

/// Garde au défilement horizontal qui la contient (la bande des jours de l'accueil) tout glissement commencé sur
/// lui. Sans elle, une fois la bande en butée, UIKit passe le glissement au défilement des pages (comportement des
/// `UIScrollView` imbriquées dans le même sens) et l'accueil change de page, vérifié au simulateur.
///
/// À poser dans le contenu du défilement à protéger. Un glissement de suivi, posé sur ce défilement, reconnu en même
/// temps que tous les autres gestes et sans annuler les touchers (les jours restent des boutons) ; par son délégué
/// (`shouldBeRequiredToFailBy`), le glissement des pages attend qu'il échoue, ce qui n'arrive pas tant que le doigt
/// bouge sur la bande. Ailleurs, il ne reçoit aucun toucher et les pages défilent comme avant. Le délégué plutôt que
/// `require(toFail:)` : ce dernier s'ajouterait au glissement des pages à chaque reconstruction de la bande, sans
/// API pour le retirer.
struct PagerSwipeLock: UIViewRepresentable {
    func makeUIView(context: Context) -> LockView {
        LockView()
    }

    func updateUIView(_ view: LockView, context: Context) {}

    static func dismantleUIView(_ view: LockView, coordinator: ()) {
        view.uninstall()
    }

    final class LockView: UIView, UIGestureRecognizerDelegate {
        private let tracker = UIPanGestureRecognizer()
        private weak var host: UIScrollView?
        private weak var pager: UIScrollView?
        private var hasLoggedMiss = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            tracker.cancelsTouchesInView = false
            tracker.delaysTouchesBegan = false
            tracker.delaysTouchesEnded = false
            tracker.delegate = self
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) n'est pas pris en charge")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { install() }
        }

        /// Au premier passage, les pages peuvent ne pas encore avoir leur largeur : nouvel essai à la mise en page.
        /// L'échec n'est journalisé qu'ici, une fois la vue dimensionnée : à l'entrée dans la fenêtre, il est normal.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil, !install(), !hasLoggedMiss, bounds.width > 0, bounds.height > 0 else { return }
            Log.app.notice("Verrou du balayage : défilement des pages introuvable")
            hasLoggedMiss = true
        }

        /// Premier défilement au-dessus de la vue : celui à protéger ; le suivant qui défile à l'horizontale : les pages.
        @discardableResult
        private func install() -> Bool {
            guard host == nil else { return true }
            var scrollViews: [UIScrollView] = []
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView { scrollViews.append(scrollView) }
                view = current.superview
            }
            guard let inner = scrollViews.first,
                  let pager = scrollViews.dropFirst().first(where: { $0.contentSize.width > $0.bounds.width + 1 })
            else { return false }
            inner.addGestureRecognizer(tracker)
            host = inner
            self.pager = pager
            return true
        }

        func uninstall() {
            host?.removeGestureRecognizer(tracker)
            host = nil
            pager = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let pager else { return false }
            return other === pager.panGestureRecognizer
        }
    }
}
