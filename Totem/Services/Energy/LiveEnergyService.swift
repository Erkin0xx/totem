import CryptoKit
import Foundation

/// Résultat du bouton « Tester » des Réglages.
struct EnergyTestOutcome: Equatable, Sendable {
    var success: Bool
    var message: String
}

/// Consommation Linky par Conso API. Les jours reçus restent en cache : la veille ne change plus
/// une fois publiée, et la dernière valeur reste affichée hors ligne. Le nombre d'appels est
/// compté sur l'iPad et plafonné (voir `EnergyFetchPolicy`) : un abus fait bloquer l'adresse IP
/// de la maison par Conso API, sans recours.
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

    @ObservationIgnored private let client: ConsoAPIClient
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let time: TimeContext
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let schedules: Bool
    @ObservationIgnored private let jitterMinutes: Int
    @ObservationIgnored private var cache: EnergyCache
    @ObservationIgnored private var ledger: EnergyRequestLedger
    @ObservationIgnored private var lastError: ConsoAPIError?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?

    static let cacheKey = "energy-cache"
    static let ledgerKey = "energy-requests"
    /// Réveil au plus tard toutes les 30 min pour réévaluer sans appeler.
    private static let maxWake: TimeInterval = 1800

    private struct Configuration {
        var prm: String
        var token: String

        var fingerprint: String {
            let digest = SHA256.hash(data: Data("\(prm)\n\(token)".utf8))
            return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        }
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
        ledger = environment.store.load(EnergyRequestLedger.self, key: Self.ledgerKey) ?? EnergyRequestLedger()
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
        publish()
        // Chaque tour consomme un appel ou s'arrête : la boucle est courte par construction.
        for _ in 0..<EnergyFetchPolicy.dailyRequestCap {
            let decision = EnergyFetchPlanner.decide(
                now: clock.now, cache: cache, ledger: ledger, jitterMinutes: jitterMinutes, time: time)
            switch decision {
            case .wait(let until, let reason):
                nextAttempt = until
                settle(reason)
                return
            case .fetch(let requests, let countsAsAttempt):
                if countsAsAttempt {
                    ledger.attempts += 1
                    ledger.lastAttemptAt = clock.now
                }
                if summary == nil { status = .loading }
                await run(requests, config: config)
                publish()
            }
        }
        settle(.dailyLimit)
    }

    private func run(_ requests: [EnergyFetchRequest], config: Configuration) async {
        for request in requests {
            if request.isReference, cache.day(request.start) != nil { continue }
            guard spendRequest(reference: request.isReference) else { break }
            do {
                var days = try await client.fetch(request, prm: config.prm, token: config.token)
                if days.isEmpty, isWindow(request) {
                    days = try await fallbackToDaily(config)
                }
                keep(days)
            } catch {
                if case .notFound = error, isWindow(request), let days = try? await fallbackToDaily(config) {
                    keep(days)
                    continue
                }
                fail(error)
                break
            }
        }
    }

    // MARK: Test depuis les Réglages

    /// Un appel réel, compté dans le plafond du jour ; les données reçues vont au cache.
    func testConnection() async -> EnergyTestOutcome {
        guard let config = configuration() else {
            return EnergyTestOutcome(success: false, message: "Saisir d'abord le jeton et un PRM de 14 chiffres.")
        }
        if let inFlight { await inFlight.value }
        prepare(config)
        let today = time.startOfDay(clock.now)
        let request = EnergyFetchRequest(
            route: .loadCurve,
            start: time.startOfDay(today, offsetDays: -EnergyFetchPolicy.loadCurveDays),
            end: today
        )
        guard spendRequest(reference: false) else {
            return EnergyTestOutcome(
                success: false,
                message: "Limite de \(EnergyFetchPolicy.dailyRequestCap) appels par jour atteinte, pour ménager Conso API. Réessayer demain."
            )
        }
        do {
            var days = try await client.fetch(request, prm: config.prm, token: config.token)
            var curveMissing = false
            if days.isEmpty {
                days = try await fallbackToDaily(config)
                curveMissing = !days.isEmpty
            }
            keep(days)
            ledger.halted = nil
            saveLedger()
            publish()
            return EnergyTestOutcome(success: true, message: testMessage(days: days, curveMissing: curveMissing))
        } catch {
            fail(error)
            return EnergyTestOutcome(success: false, message: error.message)
        }
    }

    private func testMessage(days: [EnergyDay], curveMissing: Bool) -> String {
        let format = EnergyFormat(time: time)
        guard let last = days.max(by: { $0.date < $1.date }) else {
            return "Connexion réussie, mais aucune donnée sur les 7 derniers jours. Les premières arrivent le lendemain du consentement."
        }
        let received = "\(FrenchFormat(time: time).longDate(last.date).lowercased()), \(format.kWh(last.totalKWh))"
        if curveMissing {
            return "Connexion réussie, total journalier seul (\(received)) : la courbe de charge est vide. Activer la collecte de la consommation horaire dans l'espace Enedis."
        }
        return "Connexion réussie. Dernière journée reçue : \(received)."
    }

    // MARK: Appels

    private func isWindow(_ request: EnergyFetchRequest) -> Bool {
        request.route == .loadCurve && !request.isReference
    }

    /// Compte l'appel avant de le faire : un plantage en cours de route ne libère pas le budget.
    private func spendRequest(reference: Bool) -> Bool {
        guard ledger.requests < EnergyFetchPolicy.dailyRequestCap else { return false }
        ledger.requests += 1
        if reference { ledger.referenceTried = true }
        saveLedger()
        requestsToday = ledger.requests
        return true
    }

    /// Courbe vide sur une semaine : collecte horaire probablement pas activée chez Enedis.
    /// Le total journalier, lui, existe sans activation.
    private func fallbackToDaily(_ config: Configuration) async throws(ConsoAPIError) -> [EnergyDay] {
        guard spendRequest(reference: false) else { return [] }
        let today = time.startOfDay(clock.now)
        let request = EnergyFetchRequest(route: .daily, start: time.startOfDay(today, offsetDays: -8), end: today)
        let days = try await client.fetch(request, prm: config.prm, token: config.token)
        if !days.isEmpty {
            cache.curveUnavailableSince = clock.now
            Log.energy.notice("Courbe de charge vide, total journalier seul")
        }
        return days
    }

    private func keep(_ days: [EnergyDay]) {
        lastError = nil
        Log.energy.info("Conso API : \(days.count) jours reçus")
        guard !days.isEmpty else { return }
        cache.merge(days, now: clock.now, time: time)
        saveCache()
    }

    private func fail(_ error: ConsoAPIError) {
        lastError = error
        Log.energy.error("Conso API en échec : \(error.message, privacy: .public)")
        if error.halts {
            ledger.halted = error.message
            saveLedger()
        }
    }

    // MARK: État

    private func configuration() -> Configuration? {
        guard let prm = EnergyInput.normalizedPRM(settings.value.energy.prm),
              let token = secrets.string(for: .consoToken)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty
        else { return nil }
        return Configuration(prm: prm, token: token)
    }

    private func prepare(_ config: Configuration) {
        if cache.prm != config.prm {
            cache = EnergyCache(prm: config.prm)
            saveCache()
        }
        ledger.roll(today: time.startOfDay(clock.now), fingerprint: config.fingerprint)
        saveLedger()
        requestsToday = ledger.requests
    }

    private func publish() {
        summary = EnergySummaryBuilder.summary(
            days: cache.days, now: clock.now, pricePerKWh: settings.value.energy.pricePerKWh, time: time)
    }

    private func settle(_ reason: EnergyWaitReason) {
        let yesterday = time.startOfDay(clock.now, offsetDays: -1)
        let hasYesterday = summary?.day.date == yesterday
        let next = nextAttemptText()
        let message: String
        switch reason {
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
        case .dailyLimit:
            health = .ok
            message = "Limite d'appels du jour atteinte. Nouvel essai \(next)."
        default:
            health = .ok
            message = "Données de la veille pas encore publiées. Nouvel essai \(next)."
        }
        status = summary == nil ? .failed(message) : .stale(message)
    }

    private func nextAttemptText() -> String {
        guard let nextAttempt else { return "plus tard" }
        let clockText = FrenchFormat(time: time).clock(nextAttempt)
        return time.isSameDay(nextAttempt, clock.now) ? "vers \(clockText)" : "demain vers \(clockText)"
    }

    private func scheduleWake() {
        guard schedules, configuration() != nil else { return }
        wakeTask?.cancel()
        let now = clock.now
        let latest = now.addingTimeInterval(Self.maxWake)
        let target = min(nextAttempt ?? latest, latest)
        let clock = clock
        wakeTask = Task { [weak self] in
            try? await clock.sleep(until: target)
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    private func saveCache() {
        do {
            try store.save(cache, key: Self.cacheKey)
        } catch {
            Log.energy.error("Cache énergie non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveLedger() {
        do {
            try store.save(ledger, key: Self.ledgerKey)
        } catch {
            Log.energy.error("Compteur d'appels non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}
