import Foundation

@MainActor
protocol EnergyService: TotemService {
    /// Consommation de la veille (au mieux disponible le lendemain) et comparaison J-7.
    var summary: EnergySummary? { get }
    var status: FetchStatus { get }

    /// Lance le premier chargement et, en réel, les réveils programmés. Rend la main tout de suite.
    func start()
    /// Coupe les réveils : l'instance ne relance plus d'appel d'elle-même.
    func stop()
    func refresh() async
}

extension EnergyService {
    func start() {
        Task { await self.refresh() }
    }

    func stop() {}
}

@MainActor
@Observable
final class DemoEnergyService: EnergyService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var summary: EnergySummary?
    private(set) var status = FetchStatus.idle
    private let clock: any AppClock
    private let time: TimeContext
    private let pricePerKWh: Double

    init(clock: any AppClock, time: TimeContext, pricePerKWh: Double) {
        self.clock = clock
        self.time = time
        self.pricePerKWh = pricePerKWh
        build()
    }

    func refresh() async { build() }

    private func build() {
        let yesterday = time.startOfDay(clock.now, offsetDays: -1)
        let day = Self.day(start: yesterday, scale: 1)
        let reference = Self.day(start: time.startOfDay(yesterday, offsetDays: -7), scale: 1.12)
        summary = EnergySummary(day: day, reference: reference, pricePerKWh: pricePerKWh)
        status = .loaded
    }

    /// Courbe plausible : veille la nuit, pic du matin, cuisine à midi, pic du soir.
    private static func day(start: Date, scale: Double) -> EnergyDay {
        let points = (0..<48).map { index -> EnergyPoint in
            let hour = Double(index) / 2
            var watts = 180.0
            watts += 900 * exp(-pow(hour - 7.5, 2) / 0.8)
            watts += 1400 * exp(-pow(hour - 12.5, 2) / 0.6)
            watts += 1900 * exp(-pow(hour - 19.5, 2) / 1.5)
            watts += index % 3 == 0 ? 120 : 0
            return EnergyPoint(start: start.addingTimeInterval(Double(index) * 1800), watts: watts * scale)
        }
        let total = points.reduce(0) { $0 + $1.watts * 0.5 } / 1000
        let peak = points.max { $0.watts < $1.watts }
        return EnergyDay(date: start, points: points, totalKWh: total, maxPowerW: peak?.watts, maxPowerAt: peak?.start)
    }
}

@MainActor
enum EnergyServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any EnergyService {
        switch mode {
        case .live:
            LiveEnergyService(environment: environment, settings: settings)
        case .demo:
            DemoEnergyService(clock: environment.clock, time: environment.time, pricePerKWh: settings.value.energy.pricePerKWh)
        }
    }
}
