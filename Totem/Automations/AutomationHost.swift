import Foundation

/// Ce dont les automatisations ont besoin, lu à chaque usage : un service reconstruit (bascule Réel et Démo)
/// est pris en compte sans redémarrer le moteur. Elles n'agissent que par `HouseActions` et les protocoles.
@MainActor
protocol AutomationHost: AnyObject {
    var hue: any HueService { get }
    var house: any HouseActions { get }
    var device: any DeviceService { get }
    var weather: any WeatherService { get }
    var calendar: any CalendarService { get }
    var holidays: any HolidayService { get }
    var presence: any PresenceService { get }
    var messages: any MessagesService { get }
    var notifier: any NotifierService { get }
    var router: AppRouter { get }
    var modes: ModeController { get }
    var settings: SettingsStore { get }
}

/// Branche le moteur sur le conteneur de l'app.
@MainActor
final class ServicesAutomationHost: AutomationHost {
    private unowned let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    var hue: any HueService { services.hue }
    var house: any HouseActions { services.house }
    var device: any DeviceService { services.device }
    var weather: any WeatherService { services.weather }
    var calendar: any CalendarService { services.calendar }
    var holidays: any HolidayService { services.holidays }
    var presence: any PresenceService { services.supabase.presence }
    var messages: any MessagesService { services.supabase.messages }
    var notifier: any NotifierService { services.notifier }
    var router: AppRouter { services.router }
    var modes: ModeController { services.modes }
    var settings: SettingsStore { services.settings }
}

extension AppServices {
    /// Moteur en cours, pour les Réglages.
    /// Provisoire : à remplacer par une propriété observable du conteneur (`automations`) quand le socle l'exposera.
    var automationEngine: AutomationEngine? { AutomationEngine.running }
}
