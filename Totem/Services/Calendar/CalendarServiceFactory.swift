import Foundation

@MainActor
enum CalendarServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any CalendarService {
        DemoCalendarService(clock: environment.clock, time: environment.time)
    }
}
