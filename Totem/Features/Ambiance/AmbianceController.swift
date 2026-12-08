import Foundation

/// Mémoire de l'ambiance, persistée : une seule notification de ciel du soir par jour, même après un redémarrage.
struct AmbianceState: Codable, Equatable, Sendable {
    var sunsetNotifiedAt: Date?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sunsetNotifiedAt = c.value(.sunsetNotifiedAt, default: nil)
    }
}

/// Ambiances de la maison : moment de l'accueil, cheminée, notification du ciel du soir.
@MainActor
@Observable
final class AmbianceController {
    static let stateKey = "ambiance-state"
    /// Le ciel du soir est relu à ce rythme ; aucune requête réseau, il vient de la météo déjà chargée.
    static let sunsetCheckInterval: Duration = .seconds(300)

    let fireplace: FireplaceSession
    /// Aperçu d'un moment choisi dans les Réglages, non enregistré : l'accueil revient au moment réel au relancement.
    var previewPeriod: DayPeriod?
    /// Cheminée lancée depuis les Réglages : la fermer y ramène.
    var fireplaceOpenedFromSettings = false

    @ObservationIgnored private unowned let services: AppServices
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var state: AmbianceState
    @ObservationIgnored private var opensFireplaceAtLaunch = false

    init(services: AppServices) {
        self.services = services
        fireplace = FireplaceSession(hue: { [unowned services] in services.hue }, settings: services.settings,
                                     store: services.environment.store, clock: services.environment.clock)
        state = services.environment.store.load(AmbianceState.self, key: Self.stateKey) ?? AmbianceState()
        let fireplace = fireplace
        let router = services.router
        services.modes.willActivate = { _ in
            guard fireplace.isActive else { return }
            Log.hue.info("Cheminée éteinte : un mode prend les lampes")
            await fireplace.end(.release)
            router.dismiss(.fireplace)
        }
        #if DEBUG
        // Captures d'écran dans le simulateur : `-TotemMoment evening`, `-TotemFireplace YES`.
        previewPeriod = UserDefaults.standard.string(forKey: "TotemMoment").flatMap(DayPeriod.init(rawValue:))
        opensFireplaceAtLaunch = UserDefaults.standard.bool(forKey: "TotemFireplace")
        #endif
    }

    func start() {
        guard loop == nil else { return }
        let clock = services.environment.clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkSunset()
                do { try await clock.sleep(for: Self.sunsetCheckInterval) } catch { return }
            }
        }
        let fireplace = fireplace
        Task { await fireplace.restoreAfterRelaunch() }
        if opensFireplaceAtLaunch { services.router.present(.fireplace) }
    }

    // MARK: Moment de l'accueil

    /// Moment réel, d'après l'heure, le coucher du soleil, les verdicts des automatisations et la présence.
    func moment(at now: Date) -> HomeMoment {
        let time = services.environment.time
        let engine = services.automationEngine
        let sun = engine?.sun ?? SunTimes.resolve(for: now, forecast: services.weather.snapshot?.daily ?? [],
                                                   coordinates: services.settings.value.weather.coordinates, time: time)
        return HomeMomentRules.moment(at: now, sunset: sun.sunset, today: engine?.outlook?.verdict(for: now, time: time),
                                      tomorrow: engine?.outlook?.verdict(for: time.startOfDay(now, offsetDays: 1), time: time),
                                      presence: services.supabase.presence.state,
                                      isGoodNight: services.modes.isActive(.goodNight), time: time)
    }

    /// Moment que montre l'accueil : réel ou aperçu ; nil pour la mise en page fixe si l'adaptation est coupée.
    func displayedMoment(at now: Date) -> HomeMoment? {
        HomeLayoutRules.displayedMoment(computed: moment(at: now), adaptive: services.settings.value.ambiance.adaptiveHome,
                                        preview: previewPeriod)
    }

    // MARK: Ciel du soir

    func checkSunset() async {
        let now = services.environment.clock.now
        let time = services.environment.time
        guard let sky = services.weather.snapshot?.sunsetSky,
              SunsetSkyRules.shouldNotify(sky: sky, now: now, enabled: services.settings.value.ambiance.sunsetNotificationEnabled,
                                          lastNotifiedDay: state.sunsetNotifiedAt,
                                          isGoodNight: services.modes.isActive(.goodNight), time: time) else { return }
        state.sunsetNotifiedAt = now
        save()
        do {
            try await services.notifier.send(SunsetSkyRules.message(sky, format: FrenchFormat(time: time)))
            Log.weather.info("Ciel du soir : notification envoyée, score \(sky.score, privacy: .public)")
        } catch {
            Log.weather.error("Ciel du soir : notification non envoyée, \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        do {
            try services.environment.store.save(state, key: Self.stateKey)
        } catch {
            Log.storage.error("État des ambiances non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension AppServices {
    var fireplace: FireplaceSession { ambiance.fireplace }
}
