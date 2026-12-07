import CryptoKit
import Foundation

/// Résultat du bouton « Tester » des Réglages.
struct EnergyTestOutcome: Equatable, Sendable {
    var success: Bool
    var message: String
}

/// Consommation Linky par Conso API. Les jours reçus restent en cache : la veille ne change plus
/// une fois publiée, et la dernière valeur reste affichée hors ligne. Chaque appel est compté dans
/// le stockage avant d'être fait, sous le plafond de `EnergyFetchPolicy` : un abus fait bloquer
/// l'adresse IP de la maison par Conso API, sans recours.
@MainActor
@Observable
final class LiveEnergyService: EnergyService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var summary: EnergySummary?
    private(set) var status = FetchStatus.idle
    /// Prochain appel prévu à Conso API.
    private(set) var nextAttempt: Date?
    private(set) var requestsToday = 0
    /// IP bloquée par Conso API : plus d'appel avant cette date.
    private(set) var blockedUntil: Date?

    @ObservationIgnored private let client: ConsoAPIClient
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let time: TimeContext
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let schedules: Bool
    @ObservationIgnored private let jitterMinutes: Int
    @ObservationIgnored private var cache: EnergyCache
    @ObservationIgnored private var lastError: ConsoAPIError?
    @ObservationIgnored private var ledgerUnwritable = false
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var isStopped = false

    nonisolated static let cacheKey = "energy-cache"
    nonisolated static let ledgerKey = "energy-requests"
    /// Réveil au plus tard toutes les 30 min pour réévaluer, sans appeler.
    private static let maxWake: TimeInterval = 1800

    private struct Configuration {
        var prm: String
        var token: String

        var fingerprint: String {
            let digest = SHA256.hash(data: Data("\(prm)\n\(token)".utf8))
            return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Ce qu'a donné une série d'appels.
    private struct RunOutcome {
        var received: [EnergyDay] = []
        var error: ConsoAPIError?
        var calls = 0
        var weekEmpty = false
    }

    init(
        environment: ServiceEnvironment,
        settings: SettingsStore,
        schedules: Bool = true,
        jitterMinutes: Int = Int.random(in: EnergyFetchPolicy.jitterRange),
        userAgent: String = ConsoAPIClient.defaultUserAgent
    ) {
        client = ConsoAPIClient(transport: environment.http, time: environment.time, userAgent: userAgent)
        secrets = environment.secrets
        store = environment.store
        clock = environment.clock
        time = environment.time
        self.settings = settings
        self.schedules = schedules
        self.jitterMinutes = jitterMinutes
        cache = environment.store.load(EnergyCache.self, key: Self.cacheKey) ?? EnergyCache()
    }

    // MARK: Cycle de vie

    func start() {
        isStopped = false
        Task { await self.refresh() }
    }

    func stop() {
        isStopped = true
        wakeTask?.cancel()
        wakeTask = nil
    }

    // MARK: Rafraîchissement

    func refresh() async {
        if let inFlight {
            await inFlight.value
            return
        }
        let task = Task { await self.performRefresh() }
        inFlight = task
        await task.value
        inFlight = nil
        scheduleWake()
    }

    private func performRefresh() async {
        guard let config = configuration() else {
            summary = nil
            status = .idle
            nextAttempt = nil
            health = .notConfigured("Saisir le jeton Conso API et le PRM dans Réglages, Énergie.")
            return
        }
        prepare(config)
        // Chaque tour consomme au moins un appel ou s'arrête : la boucle est courte par construction.
        rounds: for _ in 0..<EnergyFetchPolicy.dailyRequestCap {
            switch decide(config) {
            case .wait(let until, let reason):
                nextAttempt = until
                settle(reason)
                return
            case .fetch(let requests, let countsAsAttempt):
                if countsAsAttempt {
                    let now = clock.now
                    guard updateLedger(config, { $0.attempts += 1; $0.lastAttemptAt = now }) != nil else {
                        settleUnwritable()
                        return
                    }
                }
                if summary == nil { status = .loading }
                let outcome = await run(requests, config: config)
                publish()
                if ledgerUnwritable {
                    settleUnwritable()
                    return
                }
                if outcome.calls == 0 { break rounds }
            }
        }
        if case .wait(let until, let reason) = decide(config) {
            nextAttempt = until
            settle(reason)
        } else {
            nextAttempt = nil
            settle(.dailyLimit)
        }
    }

    private func decide(_ config: Configuration) -> EnergyFetchDecision {
        EnergyFetchPlanner.decide(
            now: clock.now, cache: cache, ledger: loadLedger(config), jitterMinutes: jitterMinutes, time: time)
    }

    private func run(_ requests: [EnergyFetchRequest], config: Configuration) async -> RunOutcome {
        var outcome = RunOutcome()
        for request in requests {
            if request.isReference {
                guard !outcome.weekEmpty, cache.day(request.start) == nil,
                      cache.allowsReference(request.start, now: clock.now, time: time)
                else { continue }
            }
            guard spendRequest(config, reference: request.isReference) else { break }
            outcome.calls += 1
            do {
                var days = try await client.fetch(request, prm: config.prm, token: config.token)
                noteSuccess(config)
                if days.isEmpty, isWeek(request) {
                    outcome.weekEmpty = true
                    days = try await fallbackToDaily(config, outcome: &outcome)
                }
                keep(days)
                outcome.received += days
            } catch {
                if case .notFound = error, isWeek(request) {
                    outcome.weekEmpty = true
                    do {
                        let days = try await fallbackToDaily(config, outcome: &outcome)
                        keep(days)
                        outcome.received += days
                        continue
                    } catch {
                        fail(error, config: config)
                        outcome.error = error
                        break
                    }
                }
                fail(error, config: config)
                outcome.error = error
                break
            }
        }
        if outcome.weekEmpty, outcome.received.isEmpty, outcome.error == nil {
            markNoData()
        }
        return outcome
    }

    // MARK: Test depuis les Réglages

    /// Vaut une tentative pour la veille : un appel au plus par série, compté dans le plafond,
    /// données gardées en cache. Déjà une réponse réussie aujourd'hui : réponse depuis le cache.
    func testConnection() async -> EnergyTestOutcome {
        guard let config = configuration() else {
            return EnergyTestOutcome(success: false, message: "Saisir d'abord le jeton et un PRM de 14 chiffres.")
        }
        if let inFlight { await inFlight.value }
        prepare(config)
        let now = clock.now
        let ledger = loadLedger(config)
        if let until = ledger.blockedUntil, now < until {
            return EnergyTestOutcome(success: false, message: blockedMessage(until))
        }
        if ledger.succeededToday {
            return EnergyTestOutcome(success: true, message: cachedTestMessage())
        }
        guard ledger.requests < EnergyFetchPolicy.dailyRequestCap else {
            return EnergyTestOutcome(
                success: false,
                message: "Limite de \(EnergyFetchPolicy.dailyRequestCap) appels par jour atteinte, pour ménager Conso API. Réessayer demain."
            )
        }
        guard updateLedger(config, { $0.attempts += 1; $0.lastAttemptAt = now }) != nil else {
            return EnergyTestOutcome(success: false, message: Self.unwritableMessage)
        }
        let today = time.startOfDay(now)
        let reference = time.startOfDay(today, offsetDays: -8)
        let needsReference = cache.day(reference) == nil && !ledger.referenceTried
        let requests = EnergyFetchPlanner.windowRequests(
            today: today, reference: reference, needsReference: needsReference, cache: cache, now: now, time: time)
        let outcome = await run(requests, config: config)
        publish()
        if outcome.calls == 0 {
            return EnergyTestOutcome(success: false, message: ledgerUnwritable ? Self.unwritableMessage : "Aucun appel possible pour l'instant.")
        }
        if let error = outcome.error, outcome.received.isEmpty {
            if error == .blocked, let until = loadLedger(config).blockedUntil {
                return EnergyTestOutcome(success: false, message: blockedMessage(until))
            }
            return EnergyTestOutcome(success: false, message: error.message)
        }
        return EnergyTestOutcome(success: true, message: testMessage(received: outcome.received))
    }

    private func testMessage(received: [EnergyDay]) -> String {
        guard let last = received.max(by: { $0.date < $1.date }) else {
            return "Connexion réussie, mais aucune donnée sur la dernière semaine. Les premières arrivent le lendemain du consentement ; Totem vérifiera une fois par jour."
        }
        var text = "Connexion réussie. Dernière journée reçue : \(dayText(last))."
        if !last.hasCurve {
            text += " Total journalier seul : la courbe de charge est vide. Activer la collecte de la consommation horaire dans l'espace Enedis."
        }
        if last.date != time.startOfDay(clock.now, offsetDays: -1) {
            text += " La veille n'est pas encore publiée."
        }
        return text
    }

    private func cachedTestMessage() -> String {
        guard let last = cache.days.max(by: { $0.date < $1.date }) else {
            return "Connexion déjà vérifiée aujourd'hui, sans donnée pour l'instant. Pas de nouvel appel."
        }
        return "Connexion déjà vérifiée aujourd'hui, pas de nouvel appel. Dernière journée reçue : \(dayText(last))."
    }

    private func dayText(_ day: EnergyDay) -> String {
        "\(FrenchFormat(time: time).longDate(day.date).lowercased()), \(EnergyFormat(time: time).kWh(day.totalKWh))"
    }

    // MARK: Appels

    private func isWeek(_ request: EnergyFetchRequest) -> Bool {
        request.route == .loadCurve && !request.isReference
    }

    /// Compteur relu dans le stockage puis réenregistré avant l'appel : deux instances partagent
    /// le même budget, et un compteur qu'on ne peut pas enregistrer interdit l'appel.
    private func spendRequest(_ config: Configuration, reference: Bool) -> Bool {
        let now = clock.now
        var allowed = false
        let saved = updateLedger(config) { ledger in
            let blocked = ledger.blockedUntil.map { now < $0 } ?? false
            guard ledger.requests < EnergyFetchPolicy.dailyRequestCap, !blocked, ledger.halted == nil else { return }
            ledger.requests += 1
            if reference { ledger.referenceTried = true }
            allowed = true
        }
        return allowed && saved != nil
    }

    /// Courbe vide sur une semaine : collecte horaire peut-être pas activée chez Enedis. Le total
    /// journalier existe sans activation. Une fois par jour au plus.
    private func fallbackToDaily(_ config: Configuration, outcome: inout RunOutcome) async throws(ConsoAPIError) -> [EnergyDay] {
        guard !loadLedger(config).dailyFallbackTried,
              updateLedger(config, { $0.dailyFallbackTried = true }) != nil,
              spendRequest(config, reference: false)
        else { return [] }
        outcome.calls += 1
        let today = time.startOfDay(clock.now)
        let request = EnergyFetchRequest(route: .daily, start: time.startOfDay(today, offsetDays: -8), end: today)
        let days = try await client.fetch(request, prm: config.prm, token: config.token)
        noteSuccess(config)
        if !days.isEmpty {
            cache.curveUnavailableSince = clock.now
            Log.energy.notice("Courbe de charge vide, total journalier seul")
        }
        return days
    }

    /// Ni courbe ni total sur la semaine : on passe à une sonde par jour.
    private func markNoData() {
        guard cache.noDataSince == nil else { return }
        cache.noDataSince = clock.now
        Log.energy.notice("Aucune donnée Conso API pour ce PRM, une sonde par jour")
        saveCache()
    }

    private func keep(_ days: [EnergyDay]) {
        lastError = nil
        Log.energy.info("Conso API : \(days.count) jours reçus")
        guard !days.isEmpty else { return }
        cache.merge(days, now: clock.now, time: time)
        saveCache()
    }

    private func noteSuccess(_ config: Configuration) {
        updateLedger(config) { $0.succeededToday = true }
    }

    private func fail(_ error: ConsoAPIError, config: Configuration) {
        lastError = error
        Log.energy.error("Conso API en échec : \(error.message, privacy: .public)")
        let now = clock.now
        switch error {
        case .blocked:
            updateLedger(config) { $0.blockedUntil = now.addingTimeInterval(EnergyFetchPolicy.blockPause) }
        case _ where error.halts:
            updateLedger(config) { $0.halted = error.message }
        default:
            break
        }
    }

    // MARK: Compteur d'appels

    private func loadLedger(_ config: Configuration) -> EnergyRequestLedger {
        var ledger = store.load(EnergyRequestLedger.self, key: Self.ledgerKey) ?? EnergyRequestLedger()
        ledger.roll(today: time.startOfDay(clock.now), fingerprint: config.fingerprint)
        return ledger
    }

    /// Relit, modifie et enregistre le compteur ; nil si l'enregistrement échoue.
    @discardableResult
    private func updateLedger(_ config: Configuration, _ change: (inout EnergyRequestLedger) -> Void) -> EnergyRequestLedger? {
        var ledger = loadLedger(config)
        change(&ledger)
        do {
            try store.save(ledger, key: Self.ledgerKey)
        } catch {
            ledgerUnwritable = true
            Log.energy.error("Compteur d'appels non enregistré, appels suspendus : \(error.localizedDescription, privacy: .public)")
            return nil
        }
        ledgerUnwritable = false
        requestsToday = ledger.requests
        blockedUntil = ledger.blockedUntil
        return ledger
    }

    // MARK: État

    private static let unwritableMessage = "Compteur d'appels impossible à enregistrer : appels à Conso API suspendus."

    private func configuration() -> Configuration? {
        guard let prm = EnergyInput.normalizedPRM(settings.value.energy.prm),
              let token = secrets.string(for: .consoToken)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty
        else { return nil }
        return Configuration(prm: prm, token: token)
    }

    /// Relit le cache (une autre instance a pu l'enrichir) ; un autre PRM repart de zéro.
    private func prepare(_ config: Configuration) {
        cache = store.load(EnergyCache.self, key: Self.cacheKey) ?? cache
        if cache.prm != config.prm {
            cache = EnergyCache(prm: config.prm)
            saveCache()
        }
        let ledger = loadLedger(config)
        requestsToday = ledger.requests
        blockedUntil = ledger.blockedUntil
        publish()
    }

    private func publish() {
        summary = EnergySummaryBuilder.summary(
            days: cache.days, now: clock.now, pricePerKWh: settings.value.energy.pricePerKWh, time: time)
    }

    private func settleUnwritable() {
        nextAttempt = nil
        health = .degraded(Self.unwritableMessage)
        status = summary == nil ? .failed(Self.unwritableMessage) : .stale(Self.unwritableMessage)
    }

    private func settle(_ reason: EnergyWaitReason) {
        let yesterday = time.startOfDay(clock.now, offsetDays: -1)
        let hasYesterday = summary?.day.date == yesterday
        let next = nextAttemptText()
        let message: String
        switch reason {
        case .blocked(let until):
            let text = blockedMessage(until)
            health = .unavailable(text)
            status = summary == nil ? .failed(text) : .stale(text)
            return
        case .halted(let text):
            health = .unavailable(text)
            status = summary == nil ? .failed(text) : .stale(text)
            return
        case _ where lastError != nil:
            let text = lastError?.message ?? ""
            health = .degraded(text)
            message = "\(text) Nouvel essai \(next)."
        case _ where hasYesterday:
            health = .ok
            status = .loaded
            return
        case .noData:
            health = .ok
            message = "Aucune donnée pour ce PRM pour l'instant : les premières arrivent le lendemain du consentement. Nouvel essai \(next)."
        case .dailyLimit:
            health = .ok
            message = "Limite d'appels du jour atteinte. Nouvel essai \(next)."
        default:
            health = .ok
            message = "Données de la veille pas encore publiées. Nouvel essai \(next)."
        }
        status = summary == nil ? .failed(message) : .stale(message)
    }

    private func blockedMessage(_ until: Date) -> String {
        let day = FrenchFormat(time: time).longDate(until).lowercased()
        return "Conso API a bloqué l'adresse IP de la maison pour excès de requêtes. Plus aucun appel avant le \(day), sauf changement de jeton ou de PRM."
    }

    private func nextAttemptText() -> String {
        guard let nextAttempt else { return "demain" }
        let clockText = FrenchFormat(time: time).clock(nextAttempt)
        return time.isSameDay(nextAttempt, clock.now) ? "vers \(clockText)" : "demain vers \(clockText)"
    }

    private func scheduleWake() {
        guard schedules, !isStopped, configuration() != nil else { return }
        wakeTask?.cancel()
        let now = clock.now
        let latest = now.addingTimeInterval(Self.maxWake)
        let target = min(nextAttempt ?? latest, latest)
        let clock = clock
        wakeTask = Task { [weak self] in
            try? await clock.sleep(until: target)
            guard !Task.isCancelled, let self, !self.isStopped else { return }
            await self.refresh()
        }
    }

    private func saveCache() {
        do {
            try store.save(cache, key: Self.cacheKey)
        } catch {
            Log.energy.error("Cache énergie non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}
