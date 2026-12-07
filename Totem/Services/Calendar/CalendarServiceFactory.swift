import Foundation

@MainActor
enum CalendarServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any CalendarService {
        switch mode {
        case .demo:
            DemoCalendarService(clock: environment.clock, time: environment.time) { settings.value.calendar }
        case .live:
            LiveCalendarService(store: EventKitStore(), clock: environment.clock, time: environment.time) {
                settings.value.calendar
            }
        }
    }
}
