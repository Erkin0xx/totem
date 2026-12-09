import CoreGraphics
import Foundation
import Observation

/// État du dock du bas : montré ou caché, et minuterie qui le cache (`DockRules`).
@MainActor
@Observable
final class DockController {
    private(set) var isRevealed = false
    /// Avancée du dock qui suit un glissement depuis le bas, de 0 à 1 ; nil hors glissement (`DockSwipeRules`).
    private(set) var swipeProgress: CGFloat?
    /// Épinglé : ne se cache jamais seul (VoiceOver, `-TotemDock visible`).
    var isPinned = false {
        didSet { if isPinned { reveal() } else { scheduleHide() } }
    }
    /// Interdit en mode Invité ou Bonne nuit : caché, et la poignée ne le montre pas.
    var isAllowed = true {
        didSet {
            guard isAllowed != oldValue else { return }
            if !isAllowed {
                swipeProgress = nil
                hide()
            } else if isPinned {
                // VoiceOver : le dock revient à la fin de Bonne nuit sans qu'on cherche la poignée.
                reveal()
            }
        }
    }
    @ObservationIgnored var delay: TimeInterval = DockRules.hideDelay(seconds: DockRules.defaultHideSeconds)
    /// Horloge de l'app (`services.environment.clock`), posée par la vue.
    @ObservationIgnored var clock: any AppClock = SystemClock()
    @ObservationIgnored private var lastActivity = Date.distantPast
    @ObservationIgnored private var holdUntil: Date?
    @ObservationIgnored private var touches = 0
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    /// Toucher sur la poignée, glissement depuis le bas, ou dock épinglé.
    func reveal() {
        guard isAllowed else { return }
        lastActivity = clock.now
        if !isRevealed { isRevealed = true }
        scheduleHide()
    }

    func revealFromHandle() {
        reveal()
    }

    /// Un glissement depuis le bas ne peut commencer que sur un dock permis et caché.
    var acceptsSwipe: Bool { isAllowed && !isRevealed }

    /// Le doigt monte ou descend pendant un glissement depuis le bas.
    func swipeMoved(progress: CGFloat) {
        swipeProgress = acceptsSwipe ? progress : nil
    }

    /// Fin du glissement : le dock s'ouvre, ou redescend sous le bord. Les deux changements partent ensemble, le dock
    /// repart de là où le doigt l'a laissé.
    func swipeEnded(opens: Bool) {
        swipeProgress = nil
        if opens { reveal() }
    }

    func hide() {
        cancelHide()
        holdUntil = nil
        touches = 0
        guard !isPinned || !isAllowed else { return }
        if isRevealed { isRevealed = false }
    }

    /// Doigt posé sur un bouton du dock (vrai) ou levé (faux). Posé, la minuterie s'arrête ; levé, elle repart
    /// pour tout le délai.
    func setTouching(_ isTouching: Bool) {
        touches = max(0, touches + (isTouching ? 1 : -1))
        lastActivity = clock.now
        if touches > 0 {
            cancelHide()
        } else {
            scheduleHide()
        }
    }

    /// Le menu lune vient de s'ouvrir : le dock tient le temps d'y choisir.
    func noteMenuOpened() {
        holdUntil = clock.now.addingTimeInterval(DockRules.menuHoldSeconds)
        if touches == 0 { scheduleHide() }
    }

    private func cancelHide() {
        hideTask?.cancel()
        hideTask = nil
    }

    private func scheduleHide() {
        cancelHide()
        guard isRevealed, !isPinned, touches == 0 else { return }
        let date = DockRules.hideDate(lastActivity: lastActivity, delay: delay, holdUntil: holdUntil)
        let wait = max(0, date.timeIntervalSince(clock.now))
        hideTask = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(wait))) != nil, let self else { return }
            self.hideIfDue()
        }
    }

    private func hideIfDue() {
        hideTask = nil
        if DockRules.shouldHide(now: clock.now, lastActivity: lastActivity, delay: delay, holdUntil: holdUntil,
                                isTouching: touches > 0, isPinned: isPinned) {
            holdUntil = nil
            isRevealed = false
        } else if touches == 0, !isPinned {
            // Horloge qui a reculé ou délai changé entre-temps : on recompte une fois depuis maintenant.
            lastActivity = min(lastActivity, clock.now)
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
