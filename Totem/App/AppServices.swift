import Foundation

/// Conteneur des services. Un domaine se reconstruit quand on bascule entre Réel et Démo.
@MainActor
@Observable
final class AppServices {
    let environment: ServiceEnvironment
    let settings: SettingsStore
    let router: AppRouter
    let modes = ModeController()

    private(set) var hue: any HueService
    private(set) var music: any MusicService
    private(set) var airplay: any AirPlayMonitor
    private(set) var weather: any WeatherService
    private(set) var weatherExtras: WeatherExtras
    private(set) var calendar: any CalendarService
    private(set) var contacts: any ContactsService
    private(set) var holidays: any HolidayService
    private(set) var supabase: SupabaseServices
    private(set) var energy: any EnergyService
    private(set) var notifier: any NotifierService
    private(set) var localNotifications: any LocalNotificationService
    private(set) var device: any DeviceService
    private(set) var signing: any SigningService
    private(set) var transit: any TransitService
    private(set) var travelTimes: any TravelTimeService
    private(set) var sport: any SportService
    private(set) var sites: any SiteMonitorService
    private(set) var schoolHolidays: any SchoolHolidayService
    private(set) var outings: any OutingsService
    private(set) var health: any HealthService
    private(set) var homeKit: any HomeKitService
    let externalDisplay = ExternalDisplayController()

    @ObservationIgnored private(set) var house: HouseController!
    @ObservationIgnored private(set) var kitchenTimers: KitchenTimerCenter!
    @ObservationIgnored private(set) var ambiance: AmbianceController!
    @ObservationIgnored private(set) var admin: AdminController!
    @ObservationIgnored private(set) var importantDates: ImportantDatesCenter!
    @ObservationIgnored private(set) var reports: ReportsController!
    @ObservationIgnored private(set) var wakeAlarms: WakeAlarmsController!
    @ObservationIgnored private var commandRunner: CommandRunner?
    private(set) var automations: AutomationEngine?
    @ObservationIgnored private var homeReturn: HomeReturnMonitor?
    @ObservationIgnored private var isStarted = false

    var theme: Theme { Theme.resolve(settings.value.style) }

    init(environment: ServiceEnvironment) {
        self.environment = environment
        let settings = SettingsStore(store: environment.store)
        self.settings = settings
        router = AppRouter(now: environment.clock.now, clock: environment.clock)

        func mode(_ domain: ServiceDomain) -> ServiceMode {
            Self.effectiveMode(domain, settings: settings, environment: environment)
        }
        hue = HueServiceFactory.make(mode: mode(.hue), environment: environment, settings: settings)
        music = MusicServiceFactory.make(mode: mode(.music), environment: environment, settings: settings)
        airplay = AirPlayMonitorFactory.make(mode: mode(.airplay), environment: environment, settings: settings)
        weather = WeatherServiceFactory.make(mode: mode(.weather), environment: environment, settings: settings)
        weatherExtras = WeatherExtrasFactory.make(mode: mode(.weather), environment: environment, settings: settings)
        calendar = CalendarServiceFactory.make(mode: mode(.calendar), environment: environment, settings: settings)
        contacts = ContactsServiceFactory.make(mode: mode(.contacts), environment: environment, settings: settings)
        holidays = HolidayServiceFactory.make(mode: mode(.holidays), environment: environment, settings: settings)
        supabase = SupabaseServicesFactory.make(mode: mode(.supabase), environment: environment, settings: settings)
        energy = EnergyServiceFactory.make(mode: mode(.energy), environment: environment, settings: settings)
        notifier = NotificationServicesFactory.makeNotifier(mode: mode(.notifications), environment: environment, settings: settings)
        localNotifications = NotificationServicesFactory.makeLocal(mode: mode(.notifications), environment: environment, settings: settings)
        device = DeviceServiceFactory.make(mode: mode(.device), environment: environment, settings: settings)
        signing = SigningServiceFactory.make(mode: mode(.signing), environment: environment, settings: settings)
        transit = TransitServiceFactory.make(mode: mode(.trips), environment: environment, settings: settings)
        travelTimes = TravelTimeServiceFactory.make(mode: mode(.trips), environment: environment)
        sport = SportServiceFactory.make(mode: mode(.sport), environment: environment, settings: settings)
        sites = SiteMonitorServiceFactory.make(mode: mode(.sites), environment: environment, settings: settings)
        schoolHolidays = SchoolHolidayServiceFactory.make(mode: mode(.schoolHolidays), environment: environment, settings: settings)
        outings = OutingsServiceFactory.make(mode: mode(.outings), environment: environment)
        health = HealthServiceFactory.make(mode: mode(.health), environment: environment, settings: settings)
        homeKit = HomeKitServiceFactory.make(mode: mode(.homeKit), environment: environment, settings: settings)

        house = HouseController(services: self)
        kitchenTimers = KitchenTimerCenter(services: self)
        ambiance = AmbianceController(services: self)
        admin = AdminController(services: self)
        importantDates = ImportantDatesCenter(services: self)
        reports = ReportsController(services: self)
        wakeAlarms = WakeAlarmsController(services: self)
        modes.register(CinemaModeHandler(services: self))
        modes.register(GoodNightModeHandler(services: self))
        modes.register(GuestModeHandler(services: self))
    }

    // MARK: Modes Réel et Démo

    static func isLiveAvailable(_ domain: ServiceDomain) -> Bool {
        switch domain {
        case .hue: HueServiceFactory.isLiveAvailable
        case .music: MusicServiceFactory.isLiveAvailable
        case .airplay: AirPlayMonitorFactory.isLiveAvailable
        case .weather: WeatherServiceFactory.isLiveAvailable
        case .calendar: CalendarServiceFactory.isLiveAvailable
        case .contacts: ContactsServiceFactory.isLiveAvailable
        case .holidays: HolidayServiceFactory.isLiveAvailable
        case .supabase: SupabaseServicesFactory.isLiveAvailable
        case .energy: EnergyServiceFactory.isLiveAvailable
        case .notifications: NotificationServicesFactory.isLiveAvailable
        case .device: DeviceServiceFactory.isLiveAvailable
        case .signing: SigningServiceFactory.isLiveAvailable
        case .trips: TransitServiceFactory.isLiveAvailable
        case .sport: SportServiceFactory.isLiveAvailable
        case .sites: SiteMonitorServiceFactory.isLiveAvailable
        case .schoolHolidays: SchoolHolidayServiceFactory.isLiveAvailable
        case .outings: OutingsServiceFactory.isLiveAvailable
        case .health: HealthServiceFactory.isLiveAvailable
        case .homeKit: HomeKitServiceFactory.isLiveAvailable
        }
    }

    private static func effectiveMode(_ domain: ServiceDomain, settings: SettingsStore, environment: ServiceEnvironment) -> ServiceMode {
        guard isLiveAvailable(domain) else { return .demo }
        return settings.value.demo.mode(for: domain, default: environment.defaultMode)
    }

    func requestedMode(for domain: ServiceDomain) -> ServiceMode {
        settings.value.demo.mode(for: domain, default: environment.defaultMode)
    }

    func effectiveMode(for domain: ServiceDomain) -> ServiceMode {
        Self.effectiveMode(domain, settings: settings, environment: environment)
    }

    func setMode(_ mode: ServiceMode, for domain: ServiceDomain) async {
        let before = effectiveMode(for: domain)
        settings.value.demo.modes[domain.rawValue] = mode
        guard effectiveMode(for: domain) != before else { return }
        await rebuild(domain)
    }

    /// Reconstruit un domaine, par exemple après un changement de mode ou de configuration.
    func rebuild(_ domain: ServiceDomain) async {
        let mode = effectiveMode(for: domain)
        Log.app.info("Reconstruction du domaine \(domain.rawValue, privacy: .public) en mode \(mode.rawValue, privacy: .public)")
        switch domain {
        case .hue:
            hue.stop()
            hue = HueServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { await hue.start() }
        case .music:
            music.stop()
            music = MusicServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { await music.start() }
        case .airplay:
            airplay.stop()
            airplay = AirPlayMonitorFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { airplay.start(receiverName: settings.value.music.airplayReceiverName) }
        case .weather:
            weather.stop()
            weather = WeatherServiceFactory.make(mode: mode, environment: environment, settings: settings)
            weatherExtras = WeatherExtrasFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { await weather.start() }
        case .calendar:
            calendar.stop()
            calendar = CalendarServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { await calendar.start() }
        case .contacts:
            contacts = ContactsServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { await contacts.refresh() }
        case .holidays:
            holidays = HolidayServiceFactory.make(mode: mode, environment: environment, settings: settings)
        case .supabase:
            commandRunner?.stop()
            stopSupabase()
            supabase = SupabaseServicesFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { await startSupabase() }
        case .energy:
            energy.stop()
            energy = EnergyServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { energy.start() }
        case .notifications:
            rebuildNotifier()
            localNotifications = NotificationServicesFactory.makeLocal(mode: mode, environment: environment, settings: settings)
        case .device:
            device.stop()
            device = DeviceServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { device.start() }
        case .signing:
            signing = SigningServiceFactory.make(mode: mode, environment: environment, settings: settings)
        case .trips:
            // Sans minuterie propre : la page Trajets et la carte d'accueil relancent l'appel.
            transit = TransitServiceFactory.make(mode: mode, environment: environment, settings: settings)
            travelTimes = TravelTimeServiceFactory.make(mode: mode, environment: environment)
        case .sport:
            sport.stop()
            sport = SportServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { startSport() }
        case .sites:
            sites.stop()
            sites = SiteMonitorServiceFactory.make(mode: mode, environment: environment, settings: settings)
            if isStarted { sites.start(host: ServicesSiteMonitorHost(services: self)) }
        case .schoolHolidays:
            // Sans minuterie : la page Quotidien relance la lecture quand elle est regardée.
            schoolHolidays = SchoolHolidayServiceFactory.make(mode: mode, environment: environment, settings: settings)
        case .outings:
            // Sans minuterie : la page Quotidien et la carte d'accueil relancent la lecture.
            outings = OutingsServiceFactory.make(mode: mode, environment: environment)
        case .health:
            // Sans minuterie propre : la carte d'accueil relance la lecture quand elle est regardée.
            health = HealthServiceFactory.make(mode: mode, environment: environment, settings: settings)
        case .homeKit:
            // Sans minuterie : la liste des Réglages relance la lecture quand elle est regardée.
            homeKit = HomeKitServiceFactory.make(mode: mode, environment: environment, settings: settings)
        }
    }

    /// Reconstruit le seul notifier iPhone : changement de canal, appairage ou nouvelles clés.
    func rebuildNotifier() {
        let mode = effectiveMode(for: .notifications)
        notifier = NotificationServicesFactory.makeNotifier(mode: mode, environment: environment, settings: settings)
        Log.app.info("Notifier iPhone reconstruit, canal \(self.settings.value.notifications.channel.rawValue, privacy: .public)")
    }

    // MARK: Cycle de vie

    func start() async {
        guard !isStarted else { return }
        isStarted = true
        device.start()
        device.setIdleTimerDisabled(true)
        // Avant tout service lent (Supabase, réseau) : l'accueil d'Erki ne doit pas rester visible aux invités
        // pendant le démarrage.
        await GuestModeHandler.restoreIfNeeded(self)
        airplay.start(receiverName: settings.value.music.airplayReceiverName)
        // Chaque `start()` rend la main vite et lance lui-même ses tâches longues (flux, reconnexions).
        await hue.start()
        await music.start()
        await weather.start()
        await calendar.start()
        await contacts.refresh()
        energy.start()
        startSport()
        await startSupabase()
        kitchenTimers.start()
        sites.start(host: ServicesSiteMonitorHost(services: self))
        let automations = AutomationEngine(services: self)
        self.automations = automations
        automations.start()
        let homeReturn = HomeReturnMonitor(services: self)
        self.homeReturn = homeReturn
        homeReturn.start()
        ambiance.start()
        admin.start()
        importantDates.start()
        reports.start()
        wakeAlarms.start()
    }

    /// Retour au premier plan : relance des flux et rafraîchissement.
    func didBecomeActive() async {
        guard isStarted else { return }
        device.setIdleTimerDisabled(true)
        automations?.wake()
        importantDates.wake()
        signing.refresh()
        await hue.start()
        await weather.refresh(force: false)
        await calendar.refresh()
        // Les services Supabase relisent eux-mêmes leurs tables au retour au premier plan.
    }

    private func startSport() {
        sport.start { [weak self] in self?.sportAttention ?? .none }
    }

    private func startSupabase() async {
        await supabase.auth.start()
        await supabase.recipes.start()
        await supabase.messages.start()
        await supabase.commands.start()
        await supabase.presence.start()
        await supabase.reports.start()
        let runner = CommandRunner(commands: supabase.commands, house: house, clock: environment.clock)
        commandRunner = runner
        runner.start()
    }

    private func stopSupabase() {
        supabase.recipes.stop()
        supabase.messages.stop()
        supabase.commands.stop()
        supabase.presence.stop()
        supabase.reports.stop()
    }
}
