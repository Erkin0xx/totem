import Foundation
import Observation

/// État du dock du bas : montré ou caché, et minuterie qui le cache (`DockRules`).
@MainActor
@Observable
final class DockController {
    private(set) var isRevealed = false
    /// Épinglé : ne se cache jamais seul (VoiceOver, `-TotemDock visible`).
    var isPinned = false {
        didSet { if isPinned { reveal() } else { scheduleHide() } }
    }
    /// Interdit en mode Invité ou Bonne nuit : caché, et ni le changement de page ni la poignée ne le montrent.
    var isAllowed = true {
        didSet {
            guard isAllowed != oldValue else { return }
            if !isAllowed { hide() }
        }
    }
    /// `-TotemDock hidden` : seule la poignée le montre, pour capturer le dock caché sur n'importe quelle page.
    @ObservationIgnored var revealsOnlyFromHandle = false
    @ObservationIgnored var delay: TimeInterval = DockRules.hideDelay(seconds: DockRules.defaultHideSeconds)
    @ObservationIgnored private var lastActivity = Date.distantPast
    @ObservationIgnored private var holdUntil: Date?
    @ObservationIgnored private var touches = 0
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// Montre le dock (changement de page, lancement) et relance la minuterie.
    func reveal() {
        guard isAllowed, !revealsOnlyFromHandle || isRevealed else { return }
        show()
    }

    /// Toucher sur la poignée.
    func revealFromHandle() {
        guard isAllowed else { return }
        revealsOnlyFromHandle = false
        show()
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        holdUntil = nil
        touches = 0
        guard !isPinned || !isAllowed else { return }
        if isRevealed { isRevealed = false }
    }

    /// Doigt posé sur un bouton du dock (vrai) ou levé (faux) : il ne se cache pas sous le doigt.
    func setTouching(_ isTouching: Bool) {
        touches = max(0, touches + (isTouching ? 1 : -1))
        lastActivity = now()
        if touches == 0 { scheduleHide() }
    }

    /// Le menu lune vient de s'ouvrir : le dock tient le temps d'y choisir.
    func noteMenuOpened() {
        holdUntil = now().addingTimeInterval(DockRules.menuHoldSeconds)
        scheduleHide()
    }

    private func show() {
        lastActivity = now()
        if !isRevealed { isRevealed = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard isRevealed, !isPinned else { return }
        let date = DockRules.hideDate(lastActivity: lastActivity, delay: delay, holdUntil: holdUntil)
        let wait = max(0.05, date.timeIntervalSince(now()))
        hideTask = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(wait))) != nil, let self else { return }
            self.hideIfDue()
        }
    }

    private func hideIfDue() {
        if DockRules.shouldHide(now: now(), lastActivity: lastActivity, delay: delay, holdUntil: holdUntil,
                                isTouching: touches > 0, isPinned: isPinned) {
            holdUntil = nil
            isRevealed = false
        } else {
            scheduleHide()
        }
    }
}

/// Pages en mouvement, au doigt ou lancées par le dock : leur verre passe en aplat le temps du mouvement, pour
/// ne pas recalculer le flou de chaque carte à chaque image sur l'A10.
@MainActor
@Observable
final class PagerMotion {
    private(set) var isMoving = false
    @ObservationIgnored private var lastMove = ContinuousClock.now
    @ObservationIgnored private var watcher: Task<Void, Never>?

    /// Appelé à chaque déplacement du contenu ; `isMoving` retombe `PageMotion.settleDelay` après le dernier.
    func noteMovement() {
        lastMove = .now
        guard !isMoving else { return }
        isMoving = true
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                guard (try? await Task.sleep(for: .milliseconds(60))) != nil, let self else { return }
                if ContinuousClock.now - self.lastMove >= .milliseconds(Int(PageMotion.settleDelay * 1000)) {
                    self.isMoving = false
                    return
                }
            }
        }
    }
}
