import Foundation
import Testing
@testable import Totem

/// Faux jeton et faux PRM de test, jamais de vraies valeurs.
private let testPRM = "12345678901234"
private let testToken = "test.jeton.factice"

@MainActor
struct LiveEnergyServiceTests {
    let clock = TestClock(iso("2026-12-07T09:30:00+01:00"))
    let store = InMemoryLocalStore()
    let secrets = InMemorySecretStore([.consoToken: testToken])

    private func environment(_ transport: ConsoStubTransport) -> ServiceEnvironment {
        ServiceEnvironment(clock: clock, time: .paris, secrets: secrets, store: store, http: transport, defaultMode: .live)
    }

    private func makeService(_ transport: ConsoStubTransport, prm: String = testPRM) -> (LiveEnergyService, SettingsStore) {
        let settings = SettingsStore(store: store)
        settings.value.energy.prm = prm
        settings.value.energy.pricePerKWh = 0.2
        let service = LiveEnergyService(environment: environment(transport), settings: settings,
                                        schedules: false, jitterMinutes: 10, userAgent: "Totem-iPad/test")
        return (service, settings)
    }

    /// Répond comme Conso API : courbe à 1 kW, sauf les jours listés (non publiés) ; la veille à 1,2 kW.
    private static func publishing(except unpublished: Set<String> = []) -> ConsoStubTransport {
        ConsoStubTransport { request in
            let start = request.consoQuery("dateDebut")!
            let end = request.consoQuery("dateFin")!
            var days: [String] = []
            var day = start
            while day != end {
                if !unpublished.contains(day) { days.append(day) }
                day = ConsoFixtures.nextDay(day)
            }
            if request.consoRoute == EnergyRoute.daily.rawValue {
                return .init(status: 200, body: ConsoFixtures.daily(days.map { ($0, 24000) }))
            }
            let labels = ConsoFixtures.labels(days: days)
            return .init(status: 200, body: ConsoFixtures.loadCurve(labels: labels) { index in
                days[index / 48] == "2026-12-06" ? 1200 : 1000
            })
        }
    }

    @Test func notConfiguredMakesNoCall() async {
        let transport = Self.publishing()
        let (service, _) = makeService(transport, prm: "")
        await service.refresh()
        #expect(service.health == .notConfigured("Saisir le jeton Conso API et le PRM dans Réglages, Énergie."))
        #expect(service.summary == nil)
        #expect(transport.recorded.isEmpty)
    }

    @Test func firstRefreshFetchesTheWeekAndTheReference() async throws {
        let transport = Self.publishing()
        let (service, _) = makeService(transport)
        await service.refresh()

        let requests = transport.recorded
        #expect(requests.count == 2)
        let window = try #require(requests.first)
        #expect(window.url?.absoluteString
            == "https://conso.boris.sh/api/courbe_de_charge_consommation?pointId=12345678901234&dateDebut=2026-11-30&dateFin=2026-12-07")
        #expect(window.value(forHTTPHeaderField: "Authorization") == "Bearer \(testToken)")
        #expect(window.value(forHTTPHeaderField: "User-Agent") == "Totem-iPad/test")
        #expect(window.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(requests[1].consoQuery("dateDebut") == "2026-11-29")
        #expect(requests[1].consoQuery("dateFin") == "2026-11-30")

        let summary = try #require(service.summary)
        #expect(summary.day.date == iso("2026-12-06T00:00:00+01:00"))
        #expect(abs(summary.day.totalKWh - 28.8) < 1e-9)
        #expect(summary.reference?.date == iso("2026-11-29T00:00:00+01:00"))
        #expect(abs((summary.deltaPercent ?? 0) - 20) < 1e-9)
        #expect(abs(summary.cost - 5.76) < 1e-9)
        #expect(service.status == .loaded)
        #expect(service.health == .ok)
        #expect(service.requestsToday == 2)
        #expect(service.nextAttempt == iso("2026-12-08T08:10:00+01:00"))
    }

    @Test func cachedDataNeedsNoCallEvenAfterARestart() async {
        let transport = Self.publishing()
        let (first, _) = makeService(transport)
        await first.refresh()
        await first.refresh()
        #expect(transport.recorded.count == 2)

        transport.setConsoHandler { _ in throw HTTPError.offline }
        let (restarted, _) = makeService(transport)
        await restarted.refresh()
        #expect(transport.recorded.count == 2)
        #expect(restarted.summary?.day.date == iso("2026-12-06T00:00:00+01:00"))
        #expect(restarted.status == .loaded)
    }

    @Test func unpublishedYesterdayIsRetriedInTheAfternoonOnly() async {
        let transport = Self.publishing(except: ["2026-12-06"])
        let (service, _) = makeService(transport)
        await service.refresh()
        #expect(transport.recorded.count == 2)
        #expect(service.summary?.day.date == iso("2026-12-05T00:00:00+01:00"))
        #expect(service.status == .stale("Données de la veille pas encore publiées. Nouvel essai vers 13:10."))
        #expect(service.health == .ok)

        clock.set(iso("2026-12-07T11:00:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 2)

        transport.setConsoHandler(Self.publishing().consoHandler)
        clock.set(iso("2026-12-07T13:15:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 3)
        #expect(service.summary?.day.date == iso("2026-12-06T00:00:00+01:00"))
        #expect(service.status == .loaded)
    }

    @Test func refusedTokenHaltsUntilTheConfigurationChanges() async {
        let transport = ConsoStubTransport { _ in .init(status: 401, body: ConsoFixtures.unauthorized) }
        let (service, _) = makeService(transport)
        await service.refresh()
        #expect(transport.recorded.count == 1)
        #expect(service.health == .unavailable("Jeton Conso API refusé ou PRM non autorisé (code 401)."))
        #expect(service.status == .failed("Jeton Conso API refusé ou PRM non autorisé (code 401)."))

        clock.set(iso("2026-12-07T14:00:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 1)

        try? secrets.set("autre.jeton.factice", for: .consoToken)
        transport.setConsoHandler(Self.publishing().consoHandler)
        await service.refresh()
        #expect(transport.recorded.count == 3)
        #expect(service.health == .ok)
    }

    @Test func serverErrorKeepsTheLastValue() async {
        let transport = Self.publishing()
        let (service, _) = makeService(transport)
        await service.refresh()

        clock.set(iso("2026-12-08T09:00:00+01:00"))
        transport.setConsoHandler { _ in .init(status: 500, body: #"{"status":500,"message":"Erreur inconnue. Réessayez plus tard"}"#) }
        await service.refresh()
        #expect(transport.recorded.count == 3)
        #expect(service.summary?.day.date == iso("2026-12-06T00:00:00+01:00"))
        #expect(service.health == .degraded("Conso API ou Enedis en erreur (code 500)."))
        #expect(service.status == .stale("Conso API ou Enedis en erreur (code 500). Nouvel essai vers 13:10."))
    }

    @Test func emptyLoadCurveFallsBackToDailyTotals() async throws {
        let transport = ConsoStubTransport { request in
            if request.consoRoute == EnergyRoute.loadCurve.rawValue {
                return .init(status: 200, body: ConsoFixtures.emptyCurve)
            }
            return .init(status: 200, body: ConsoFixtures.daily([("2026-11-29", 10000), ("2026-12-06", 12000)]))
        }
        let (service, _) = makeService(transport)
        await service.refresh()
        #expect(transport.recorded.map(\.consoRoute) == [EnergyRoute.loadCurve.rawValue, EnergyRoute.daily.rawValue])
        #expect(transport.recorded[1].consoQuery("dateDebut") == "2026-11-29")
        let summary = try #require(service.summary)
        #expect(!summary.day.hasCurve)
        #expect(summary.day.totalKWh == 12)
        #expect(summary.reference?.totalKWh == 10)
        #expect(service.status == .loaded)
    }

    @Test func requestsNeverExceedTheDailyCap() async {
        let transport = ConsoStubTransport { _ in .init(status: 500, body: "") }
        let (service, _) = makeService(transport)
        for hour in [9, 10, 13, 14, 16, 18, 21] {
            clock.set(iso("2026-12-07T\(String(format: "%02d", hour)):30:00+01:00"))
            await service.refresh()
        }
        #expect(transport.recorded.count <= EnergyFetchPolicy.dailyRequestCap)
        #expect(await service.testConnection().success == false)
        #expect(transport.recorded.count <= EnergyFetchPolicy.dailyRequestCap)
    }

    @Test func testConnectionReportsTheLastDayAndFillsTheCache() async {
        let transport = Self.publishing()
        let (service, _) = makeService(transport)
        let outcome = await service.testConnection()
        #expect(outcome == EnergyTestOutcome(success: true, message: "Connexion réussie. Dernière journée reçue : dimanche 6 décembre, 28,8\u{00A0}kWh."))
        #expect(transport.recorded.count == 2)
        await service.refresh()
        #expect(transport.recorded.count == 2)
        #expect(service.status == .loaded)

        let again = await service.testConnection()
        #expect(again.success)
        #expect(again.message.hasPrefix("Connexion déjà vérifiée aujourd'hui, pas de nouvel appel."))
        #expect(transport.recorded.count == 2)
    }

    @Test func testConnectionWithoutConfiguration() async {
        let transport = Self.publishing()
        let (service, _) = makeService(transport, prm: "123")
        let outcome = await service.testConnection()
        #expect(!outcome.success)
        #expect(transport.recorded.isEmpty)
    }

    @Test func anotherPRMStartsFromAnEmptyCache() async {
        let transport = Self.publishing()
        let (service, settings) = makeService(transport)
        await service.refresh()
        settings.value.energy.prm = "98765432109876"
        transport.setConsoHandler { _ in throw HTTPError.offline }
        await service.refresh()
        #expect(service.summary == nil)
        // Plafond atteint (2 appels pour l'ancien PRM, 1 pour le nouveau) : reprise le lendemain.
        #expect(service.status == .failed("Connexion impossible. Nouvel essai demain vers 8:10."))
        #expect(transport.recorded.count == EnergyFetchPolicy.dailyRequestCap)
    }

    @Test func factoryServesLiveAndDemo() {
        let settings = SettingsStore(store: store)
        let env = environment(Self.publishing())
        #expect(EnergyServiceFactory.isLiveAvailable)
        #expect(EnergyServiceFactory.make(mode: .live, environment: env, settings: settings) is LiveEnergyService)
        #expect(EnergyServiceFactory.make(mode: .demo, environment: env, settings: settings) is DemoEnergyService)
    }

    // MARK: Cycle de vie

    private func scheduledService(_ transport: ConsoStubTransport) -> LiveEnergyService {
        let settings = SettingsStore(store: store)
        settings.value.energy.prm = testPRM
        return LiveEnergyService(environment: environment(transport), settings: settings,
                                 schedules: true, jitterMinutes: 10, userAgent: "Totem-iPad/test")
    }

    @Test func startReturnsAtOnceAndWakesUpForTheAfternoonRetry() async {
        let transport = Self.publishing(except: ["2026-12-06"])
        let service = scheduledService(transport)
        service.start()
        #expect(transport.recorded.isEmpty)
        #expect(await consoWaitUntil { transport.recorded.count == 2 && service.nextAttempt != nil })
        transport.setConsoHandler(Self.publishing().consoHandler)
        clock.set(iso("2026-12-07T13:20:00+01:00"))
        #expect(await consoWaitUntil { transport.recorded.count == 3 })
        service.stop()
    }

    @Test func stoppedServiceNoLongerCallsByItself() async {
        let transport = Self.publishing(except: ["2026-12-06"])
        let service = scheduledService(transport)
        service.start()
        #expect(await consoWaitUntil { transport.recorded.count == 2 && service.nextAttempt != nil })
        service.stop()
        clock.set(iso("2026-12-07T13:20:00+01:00"))
        #expect(await !consoWaitUntil(turns: 300) { transport.recorded.count > 2 })
    }

    @Test func demoStartLoadsAndStopIsHarmless() async {
        let demo: any EnergyService = DemoEnergyService(clock: clock, time: .paris, pricePerKWh: 0.2)
        demo.start()
        demo.stop()
        #expect(demo.summary != nil)
    }

    // MARK: Non-régression sur le nombre d'appels

    /// Nouveau consentement : rien de publié deux jours de suite. Au plus 2 appels le premier jour
    /// (courbe, puis total journalier une fois), 1 sonde ensuite.
    @Test func noDataPublishedForTwoDays() async {
        let transport = ConsoStubTransport { request in
            request.consoRoute == EnergyRoute.loadCurve.rawValue
                ? .init(status: 200, body: ConsoFixtures.emptyCurve)
                : .init(status: 200, body: ConsoFixtures.daily([]))
        }
        let (service, _) = makeService(transport)
        for hour in ["09:30", "13:30", "16:45", "20:10"] {
            clock.set(iso("2026-12-07T\(hour):00+01:00"))
            await service.refresh()
        }
        #expect(transport.recorded.map(\.consoRoute) == [EnergyRoute.loadCurve.rawValue, EnergyRoute.daily.rawValue])
        #expect(service.status == .failed("Aucune donnée pour ce PRM pour l'instant : les premières arrivent le lendemain du consentement. Nouvel essai demain vers 8:10."))

        for hour in ["07:00", "09:30", "13:30", "18:00"] {
            clock.set(iso("2026-12-08T\(hour):00+01:00"))
            await service.refresh()
        }
        #expect(transport.recorded.count == 3)
        #expect(transport.recorded[2].consoRoute == EnergyRoute.daily.rawValue)

        transport.setConsoHandler(Self.publishing().consoHandler)
        clock.set(iso("2026-12-09T09:30:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 4)
        #expect(service.summary?.day.date == iso("2026-12-08T00:00:00+01:00"))
        #expect(service.summary?.day.hasCurve == false)
    }

    /// Régime normal : la veille au matin, puis Tester à 8 h 30 avant publication. Le test vaut
    /// la tentative du matin ; le refresh qui suit n'appelle pas ; une seule reprise l'après-midi.
    @Test func testerAtHalfPastEightBeforePublication() async {
        let transport = Self.publishing()
        let (service, _) = makeService(transport)
        clock.set(iso("2026-12-06T09:30:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 2)

        transport.setConsoHandler(Self.publishing(except: ["2026-12-06"]).consoHandler)
        clock.set(iso("2026-12-07T08:30:00+01:00"))
        let outcome = await service.testConnection()
        #expect(outcome.success)
        #expect(outcome.message.hasSuffix("La veille n'est pas encore publiée."))
        #expect(transport.recorded.count == 3)

        await service.refresh()
        clock.set(iso("2026-12-07T10:00:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 3)
        #expect(service.status == .stale("Données de la veille pas encore publiées. Nouvel essai vers 13:10."))

        transport.setConsoHandler(Self.publishing().consoHandler)
        clock.set(iso("2026-12-07T13:15:00+01:00"))
        await service.refresh()
        #expect(transport.recorded.count == 4)
        #expect(service.status == .loaded)
        clock.set(iso("2026-12-07T18:00:00+01:00"))
        await service.refresh()
        #expect(await service.testConnection().message.hasPrefix("Connexion déjà vérifiée"))
        #expect(transport.recorded.count == 4)
    }

    @Test func blockedAddressPausesSevenDays() async {
        let transport = ConsoStubTransport { _ in .init(status: 403, body: ConsoFixtures.blockedPage) }
        let (service, _) = makeService(transport)
        await service.refresh()
        #expect(transport.recorded.count == 1)
        #expect(service.blockedUntil == iso("2026-12-14T09:30:00+01:00"))
        #expect(service.health.message?.hasPrefix("Conso API a bloqué l'adresse IP de la maison") == true)

        clock.set(iso("2026-12-10T09:30:00+01:00"))
        await service.refresh()
        #expect(await service.testConnection().success == false)
        #expect(transport.recorded.count == 1)

        try? secrets.set("autre.jeton.factice", for: .consoToken)
        transport.setConsoHandler(Self.publishing().consoHandler)
        await service.refresh()
        #expect(transport.recorded.count > 1)
        #expect(service.blockedUntil == nil)
    }

    @Test func twoInstancesShareOneBudget() async {
        let transport = ConsoStubTransport { _ in .init(status: 500, body: "") }
        let (first, _) = makeService(transport)
        let (second, _) = makeService(transport)
        _ = await first.testConnection()
        _ = await second.testConnection()
        _ = await first.testConnection()
        _ = await second.testConnection()
        clock.set(iso("2026-12-07T16:00:00+01:00"))
        await first.refresh()
        await second.refresh()
        #expect(transport.recorded.count == EnergyFetchPolicy.dailyRequestCap)
    }

    @Test func unwritableCounterMeansNoCall() async {
        let transport = Self.publishing()
        let settings = SettingsStore(store: store)
        settings.value.energy.prm = testPRM
        let env = ServiceEnvironment(clock: clock, time: .paris, secrets: secrets,
                                     store: ConsoReadOnlyLedgerStore(base: store), http: transport, defaultMode: .live)
        let service = LiveEnergyService(environment: env, settings: settings, schedules: false, jitterMinutes: 10)
        await service.refresh()
        #expect(transport.recorded.isEmpty)
        #expect(service.status == .failed("Compteur d'appels impossible à enregistrer : appels à Conso API suspendus."))
        #expect(await service.testConnection().success == false)
        #expect(transport.recorded.isEmpty)
    }
}

/// Laisse tourner les tâches jusqu'à ce que la condition soit vraie.
@MainActor
private func consoWaitUntil(turns: Int = 2000, _ condition: () -> Bool) async -> Bool {
    for _ in 0..<turns {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Stockage dont le compteur d'appels ne peut pas s'enregistrer.
private struct ConsoReadOnlyLedgerStore: LocalStore {
    struct Refused: Error {}
    let base: InMemoryLocalStore

    func load<Value: Decodable>(_ type: Value.Type, key: String) -> Value? { base.load(type, key: key) }

    func save<Value: Encodable>(_ value: Value, key: String) throws {
        if key == LiveEnergyService.ledgerKey { throw Refused() }
        try base.save(value, key: key)
    }

    func remove(key: String) { base.remove(key: key) }
}

extension ConsoStubTransport {
    /// Comportement de ce transport, à rebrancher sur un autre.
    var consoHandler: @Sendable (URLRequest) throws -> Reply {
        { [self] request in try reply(request) }
    }
}
