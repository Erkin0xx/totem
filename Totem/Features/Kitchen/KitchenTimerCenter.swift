import AudioToolbox
import Foundation

/// Son de fin de minuteur. Abstrait pour que les tests restent muets.
@MainActor
protocol KitchenAlarm {
    func play()
}

/// Son système : aucune ressource ni configuration d'`AVAudioSession` (le lot Son la garde en
/// `.ambient` pour ne pas couper l'app Musique).
struct SystemKitchenAlarm: KitchenAlarm {
    /// `alarm.caf` du système.
    private static let soundId: SystemSoundID = 1005

    func play() {
        AudioServicesPlaySystemSound(Self.soundId)
    }
}

/// Minuteurs de cuisine en cours, partagés par toute l'app pour survivre à la fermeture du mode cuisine.
///
/// Le décompte suit l'horloge injectée : une seule tâche dort jusqu'à la prochaine échéance
/// (pas de réveil à la seconde quand rien ne sonne). À la fin : son répété toutes les 5 s pendant
/// 2 minutes au plus, clignotement de la lampe de la cuisine, notification iPhone. La notification
/// locale est programmée dès le lancement, pour sonner même si Totem est en arrière-plan.
@MainActor
@Observable
final class KitchenTimerCenter {
    static let ringInterval: TimeInterval = 5
    static let ringDuration: TimeInterval = 120
    /// Minuteur fini pendant que l'app était fermée depuis plus longtemps : rangé sans sonner.
    static let staleAfter: TimeInterval = 5 * 60
    static let historyLimit = 50
    private static let timersKey = "kitchen.timers"
    private static let historyKey = "kitchen.timerHistory"

    private(set) var timers: [KitchenTimer] = []
    /// Minuteurs finis qui sonnent jusqu'à ce qu'on les arrête, avec l'heure de fin.
    private(set) var ringing: [KitchenTimer.ID: Date] = [:]
    private(set) var history: [KitchenTimerRecord] = []

    @ObservationIgnored var alarm: any KitchenAlarm = SystemKitchenAlarm()
    @ObservationIgnored private unowned let services: AppServices
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var lastRingAt: Date?
    @ObservationIgnored private var hasRequestedAuthorization = false
    /// Dernière opération de notification de chaque minuteur : la suivante l'attend, pour qu'une
    /// annulation ne passe jamais avant la programmation qu'elle doit défaire.
    @ObservationIgnored private var notificationQueue: [KitchenTimer.ID: (token: UUID, task: Task<Void, Never>)] = [:]

    init(services: AppServices) {
        self.services = services
        let store = services.environment.store
        timers = store.load([KitchenTimer].self, key: Self.timersKey) ?? []
        history = store.load([KitchenTimerRecord].self, key: Self.historyKey) ?? []
    }

    private var clock: any AppClock { services.environment.clock }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let now = clock.now
        let stale = timers.filter { timer in timer.endsAt.map { now.timeIntervalSince($0) > Self.staleAfter } ?? false }
        for timer in stale {
            record(timer, outcome: .finished, at: timer.endsAt ?? now)
        }
        timers.removeAll { timer in stale.contains { $0.id == timer.id } }
        persist()
        tick()
    }

    func stop() {
        isStarted = false
        loop?.cancel()
        loop = nil
    }

    // MARK: Actions

    @discardableResult
    func start(name: String, duration: TimeInterval) -> KitchenTimer {
        let timer = KitchenTimer.started(name: name.nonEmptyTrimmed ?? "Minuteur", duration: max(1, duration), at: clock.now)
        timers.append(timer)
        Log.kitchen.info("Minuteur lancé : \(timer.name, privacy: .public), \(Int(exactly: timer.duration.rounded()) ?? 0) s")
        scheduleNotification(for: timer)
        persist()
        reschedule()
        return timer
    }

    @discardableResult
    func start(_ preset: TimerPreset) -> KitchenTimer {
        start(name: preset.name, duration: preset.duration)
    }

    func pause(_ id: KitchenTimer.ID) {
        guard let index = timers.firstIndex(where: { $0.id == id }), ringing[id] == nil else { return }
        timers[index] = timers[index].paused(at: clock.now)
        cancelNotification(for: id)
        persist()
        reschedule()
    }

    func resume(_ id: KitchenTimer.ID) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[index] = timers[index].resumed(at: clock.now)
        scheduleNotification(for: timers[index])
        persist()
        reschedule()
    }

    /// Ajoute du temps ; un minuteur qui sonne repart pour la durée ajoutée.
    func extend(_ id: KitchenTimer.ID, by seconds: TimeInterval) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        let now = clock.now
        var timer = timers[index]
        if ringing.removeValue(forKey: id) != nil {
            timer = KitchenTimer.started(name: timer.name, duration: seconds, at: now, id: timer.id)
        } else if let endsAt = timer.endsAt {
            timer.endsAt = endsAt.addingTimeInterval(seconds)
            timer.duration += seconds
        } else {
            timer.remainingWhenPaused = (timer.remainingWhenPaused ?? timer.duration) + seconds
            timer.duration += seconds
        }
        timers[index] = timer
        if !timer.isPaused { scheduleNotification(for: timer) }
        persist()
        reschedule()
    }

    /// Arrête un minuteur : celui qui sonne se tait, celui qui tournait est annulé.
    func stop(_ id: KitchenTimer.ID) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        let timer = timers.remove(at: index)
        if ringing.removeValue(forKey: id) == nil {
            record(timer, outcome: .cancelled, at: clock.now)
        }
        cancelNotification(for: id)
        persist()
        reschedule()
    }

    func isRinging(_ id: KitchenTimer.ID) -> Bool {
        ringing[id] != nil
    }

    // MARK: Décompte

    /// Constate les minuteurs finis et fait sonner. Appelé par la boucle, et par les tests.
    func tick() {
        let now = clock.now
        let finished = timers.filter { ringing[$0.id] == nil && $0.isFinished(at: now) }
        for timer in finished {
            finish(timer, at: now)
        }
        if !finished.isEmpty { persist() }
        let isAlarmDue = ringing.values.contains { now.timeIntervalSince($0) < Self.ringDuration }
        if isAlarmDue, lastRingAt.map({ now.timeIntervalSince($0) >= Self.ringInterval - 0.5 }) ?? true {
            alarm.play()
            lastRingAt = now
        }
        reschedule()
    }

    private func finish(_ timer: KitchenTimer, at now: Date) {
        ringing[timer.id] = now
        lastRingAt = nil
        record(timer, outcome: .finished, at: timer.endsAt ?? now)
        Log.kitchen.info("Minuteur terminé : \(timer.name, privacy: .public)")
        let services = services
        if let lightId = services.settings.value.hue.kitchenLightId {
            Task {
                do {
                    try await services.hue.blink(lightId)
                } catch {
                    Log.hue.error("Clignotement de la cuisine en échec : \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        let message = PushMessage(title: "Minuteur terminé", body: "\(timer.name) : c'est prêt.", priority: .high, tags: ["alarm_clock"])
        Task {
            do {
                try await services.notifier.send(message)
            } catch {
                Log.notifications.error("Notification iPhone de fin de minuteur en échec : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func reschedule() {
        loop?.cancel()
        loop = nil
        guard isStarted else { return }
        let now = clock.now
        var wake = timers.filter { ringing[$0.id] == nil }.compactMap(\.endsAt).min()
        if ringing.values.contains(where: { now.timeIntervalSince($0) < Self.ringDuration }) {
            let nextRing = (lastRingAt ?? now).addingTimeInterval(Self.ringInterval)
            wake = min(wake ?? nextRing, nextRing)
        }
        guard let wake else { return }
        let clock = clock
        loop = Task { [weak self] in
            try? await clock.sleep(until: wake)
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    // MARK: Notifications et stockage

    private static func notificationId(_ id: KitchenTimer.ID) -> String {
        "kitchen-timer-\(id.uuidString)"
    }

    private func scheduleNotification(for timer: KitchenTimer) {
        guard let endsAt = timer.endsAt else { return }
        let notifications = services.localNotifications
        let shouldRequest = !hasRequestedAuthorization
        hasRequestedAuthorization = true
        let id = Self.notificationId(timer.id)
        let body = "\(timer.name) : c'est prêt."
        enqueueNotification(for: timer.id) {
            if shouldRequest { await notifications.requestAuthorization() }
            do {
                try await notifications.schedule(id: id, title: "Minuteur terminé", body: body, at: endsAt)
            } catch {
                Log.notifications.error("Notification de minuteur non programmée : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func cancelNotification(for timerId: KitchenTimer.ID) {
        let notifications = services.localNotifications
        let id = Self.notificationId(timerId)
        enqueueNotification(for: timerId) {
            notifications.cancel(id: id)
        }
    }

    private func enqueueNotification(for timerId: KitchenTimer.ID, _ operation: @escaping @MainActor () async -> Void) {
        let previous = notificationQueue[timerId]?.task
        let token = UUID()
        let task = Task { [weak self] in
            await previous?.value
            await operation()
            if self?.notificationQueue[timerId]?.token == token {
                self?.notificationQueue.removeValue(forKey: timerId)
            }
        }
        notificationQueue[timerId] = (token, task)
    }

    /// Attend que les programmations et annulations en cours soient passées (tests, arrêt).
    func notificationsSettled() async {
        for entry in Array(notificationQueue.values) {
            await entry.task.value
        }
    }

    private func record(_ timer: KitchenTimer, outcome: KitchenTimerRecord.Outcome, at date: Date) {
        history.insert(KitchenTimerRecord(id: timer.id, name: timer.name, duration: timer.duration, outcome: outcome, endedAt: date), at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
    }

    private func persist() {
        let store = services.environment.store
        do {
            try store.save(timers, key: Self.timersKey)
            try store.save(history, key: Self.historyKey)
        } catch {
            Log.storage.error("Minuteurs non enregistrés : \(error.localizedDescription, privacy: .public)")
        }
    }
}
