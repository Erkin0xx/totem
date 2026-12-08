import Foundation

/// Ce que l'écran des réveils affiche : le jour visé, le choix en vigueur et le défaut du jour.
struct WakeAlarmsSnapshot: Equatable, Sendable {
    var choice: WakeAlarmChoice
    var defaultChoice: WakeAlarmChoice
    /// Ce que le raccourci lirait aujourd'hui : la ligne enregistrée pour ce jour, s'il y en a une.
    var stored: WakeAlarmChoice?
    var calendarReadable: Bool
    /// Lecture de Supabase en échec : le défaut est montré, l'enregistrement reste possible.
    var loadError: String?
}

/// Réveils de demain (décision 026) : rassemble les faits du jour visé (statut de l'agenda, férié), propose le
/// choix par défaut, enregistre le choix d'Erki puis prévient l'iPhone. En tâche de fond, pose le défaut du
/// prochain matin dans Supabase tant qu'Erki n'a rien choisi, pour que l'automatisation de 22 h 30 trouve
/// toujours un choix.
@MainActor
@Observable
final class WakeAlarmsController {
    /// Le défaut dépend de l'agenda : relu toutes les 30 minutes, écrit seulement s'il a changé.
    static let checkInterval: Duration = .seconds(30 * 60)

    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored let time: TimeContext
    @ObservationIgnored private let service: @MainActor () -> any WakeAlarmsService
    @ObservationIgnored private let settings: @MainActor () -> WakeAlarmSettings
    @ObservationIgnored private let facts: @MainActor (Date) async -> WakeDayFacts
    @ObservationIgnored private let notifier: @MainActor () -> any NotifierService
    @ObservationIgnored private let shortcutName: String
    /// Dernier choix connu en base, pour ne relire Supabase que si le jour ou le défaut change.
    @ObservationIgnored private var lastKnown: WakeAlarmChoice?
    @ObservationIgnored private var lastKnownDefault: WakeAlarmChoice?
    /// Service auquel se rapporte ce cache : un autre service (démo vers réel, autre projet) le vide.
    @ObservationIgnored private var cacheOwner: ObjectIdentifier?
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Réglages, droit d'écrire et service au dernier passage : un changement relance le défaut sans attendre.
    @ObservationIgnored private var lastTrigger: Trigger?
    @ObservationIgnored private var isEnsuring = false
    @ObservationIgnored private var needsRerun = false

    private struct Trigger: Equatable {
        var settings: WakeAlarmSettings
        var canWrite: Bool
        var service: ObjectIdentifier
    }

    convenience init(services: AppServices) {
        let environment = services.environment
        self.init(
            clock: environment.clock, time: environment.time,
            service: { [unowned services] in services.supabase.wakeAlarms },
            settings: { [unowned services] in
                let saved = services.settings.value.wakeAlarms
                return saved.isEmpty && services.supabase.wakeAlarms.mode == .demo ? .demo : saved
            },
            facts: { [unowned services] day in await Self.facts(for: day, services: services) },
            notifier: { [unowned services] in services.notifier }
        )
    }

    init(clock: any AppClock, time: TimeContext,
         service: @escaping @MainActor () -> any WakeAlarmsService,
         settings: @escaping @MainActor () -> WakeAlarmSettings,
         facts: @escaping @MainActor (Date) async -> WakeDayFacts,
         notifier: @escaping @MainActor () -> any NotifierService,
         shortcutName: String = ShortcutCatalog.wakeAlarmsName) {
        self.clock = clock
        self.time = time
        self.service = service
        self.settings = settings
        self.facts = facts
        self.notifier = notifier
        self.shortcutName = shortcutName
    }

    var alarms: [WallClock] { settings().alarms }
    var isDemo: Bool { service().mode == .demo }
    var now: Date { clock.now }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.ensureDefault()
                guard let clock = self?.clock else { return }
                try? await clock.sleep(for: Self.checkInterval)
            }
        }
        observeTriggers()
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    private func currentTrigger() -> Trigger {
        let service = service()
        return Trigger(settings: settings(), canWrite: service.canWrite, service: ObjectIdentifier(service))
    }

    /// Connexion à Supabase, changement de service ou des réglages des réveils : le défaut est reposé tout de
    /// suite, sans attendre le prochain passage de la boucle.
    private func observeTriggers() {
        lastTrigger = currentTrigger()
        withObservationTracking {
            _ = currentTrigger()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.loop != nil else { return }
                let changed = self.currentTrigger() != self.lastTrigger
                self.observeTriggers()
                if changed { await self.ensureDefault() }
            }
        }
    }

    /// Vide le cache si le service a changé depuis la dernière lecture.
    private func syncCache(with service: any WakeAlarmsService) {
        let owner = ObjectIdentifier(service)
        guard cacheOwner != owner else { return }
        cacheOwner = owner
        lastKnown = nil
        lastKnownDefault = nil
    }

    func targetDay() -> Date {
        WakeAlarmRules.targetDay(now: clock.now, time: time)
    }

    // MARK: Écran

    func load() async -> WakeAlarmsSnapshot {
        let day = targetDay()
        let dayFacts = await facts(day)
        let defaultChoice = WakeAlarmRules.defaultChoice(dayFacts, settings: settings(), time: time)
        var stored: WakeAlarmChoice?
        var loadError: String?
        let service = service()
        syncCache(with: service)
        do {
            stored = try await service.choice(for: day)
            lastKnown = stored
        } catch {
            loadError = error.localizedDescription
        }
        return WakeAlarmsSnapshot(
            choice: WakeAlarmRules.effectiveChoice(stored: stored, defaultChoice: defaultChoice),
            defaultChoice: defaultChoice, stored: stored, calendarReadable: dayFacts.calendarReadable,
            loadError: loadError
        )
    }

    /// Enregistre le choix d'Erki, puis prévient l'iPhone si le raccourci doit lire autre chose qu'avant.
    /// Un choix égal au défaut reste un défaut : un RTT posé ensuite le fera encore suivre.
    /// Renvoie le message à afficher ; lève une erreur si l'enregistrement échoue.
    func save(_ enabled: Set<WallClock>, snapshot: WakeAlarmsSnapshot) async throws -> String {
        let choice = WakeAlarmRules.savedChoice(enabled, defaultChoice: snapshot.defaultChoice)
        let service = service()
        syncCache(with: service)
        let previous = snapshot.stored
        // La base refuse de repasser une ligne manuelle en défaut par mise à jour : on la retire d'abord.
        let manualStored = previous.map { !$0.isDefault && $0.day == choice.day } == true
            || lastKnown.map { !$0.isDefault && $0.day == choice.day } == true
        if choice.isDefault, manualStored {
            try await service.clear(choice.day)
        }
        try await service.save(choice)
        lastKnown = choice
        guard previous?.enabled != choice.enabled || previous == nil else {
            return "Enregistré. Rien ne change pour l'iPhone."
        }
        let message = WakeAlarmRules.message(choice, shortcutName: shortcutName, format: FrenchFormat(time: time))
        let notifier = notifier()
        do {
            try await notifier.send(message)
        } catch {
            Log.notifications.error("Notification des réveils non envoyée : \(error.localizedDescription, privacy: .public)")
            return "Enregistré, mais la notification n'est pas partie : \(error.localizedDescription) Le raccourci de 22 h 30 lira quand même le choix."
        }
        if service.mode == .demo || notifier.mode == .demo {
            return "Démo : choix gardé sur l'iPad, rien ne part vers l'iPhone."
        }
        return "Enregistré. L'iPhone a reçu une notification pour régler ses alarmes."
    }

    // MARK: Tâche de fond

    /// Pose le défaut du prochain matin si Erki n'a rien choisi, ou le met à jour s'il a changé (RTT posé
    /// dans la journée). Ne touche jamais au choix d'Erki ni n'envoie de notification.
    func ensureDefault() async {
        // Un seul passage à la fois ; une demande pendant un passage en relance un autre à la fin.
        guard !isEnsuring else {
            needsRerun = true
            return
        }
        isEnsuring = true
        defer { isEnsuring = false }
        repeat {
            needsRerun = false
            await writeDefaultIfNeeded()
        } while needsRerun
    }

    private func writeDefaultIfNeeded() async {
        let settings = settings()
        let service = service()
        syncCache(with: service)
        guard !settings.isEmpty, service.canWrite else { return }
        let day = targetDay()
        let defaultChoice = WakeAlarmRules.defaultChoice(await facts(day), settings: settings, time: time)
        if let lastKnown, lastKnown.day == day, lastKnownDefault == defaultChoice,
           !WakeAlarmRules.needsDefaultWrite(stored: lastKnown, defaultChoice: defaultChoice) { return }
        do {
            let stored = try await service.choice(for: day)
            // Pendant la lecture, Erki a pu enregistrer son choix ou le service changer : ne rien écraser.
            // La base refuse aussi de repasser une ligne manuelle en défaut (migration 0006).
            guard cacheOwner == ObjectIdentifier(service) else { return }
            lastKnownDefault = defaultChoice
            guard lastKnown.map({ $0.day == day && !$0.isDefault }) != true else { return }
            guard WakeAlarmRules.needsDefaultWrite(stored: stored, defaultChoice: defaultChoice) else {
                lastKnown = stored
                return
            }
            try await service.save(defaultChoice)
            lastKnown = defaultChoice
            Log.app.info("Réveils par défaut posés pour \(HouseLogRules.dayKey(day, time: self.time), privacy: .public)")
        } catch {
            Log.app.error("Réveils par défaut non posés : \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Faits du jour

    /// Statut du jour (agenda, sauf le calendrier de sa copine) et férié, par les règles et services existants.
    static func facts(for day: Date, services: AppServices) async -> WakeDayFacts {
        let time = services.environment.time
        let start = time.startOfDay(day)
        let calendar = services.calendar
        let readable = calendar.authorization == .fullAccess
        var status: DayStatusKind?
        if readable {
            let statuses = await calendar.dayStatuses(in: time.dayInterval(containing: start))
            status = DayStatusRules.status(on: start, in: statuses, time: time)?.kind
            #if DEBUG
            if let forced = DebugLaunch.wakeStatus { status = forced }
            #endif
        }
        let year = time.calendar.component(.year, from: start)
        let holiday = await services.holidays.holidays(year: year).first { $0.date == start }?.name
        return WakeDayFacts(day: start, status: status, holiday: holiday, calendarReadable: readable)
    }
}
