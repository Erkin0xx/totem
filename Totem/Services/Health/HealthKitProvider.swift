import Foundation
import HealthKit

/// Lecture HealthKit, prête mais inactive : il faut l'entitlement `com.apple.developer.healthkit`,
/// que SideStore ne pose pas avec un compte gratuit (décision 016). Non vérifiée sur l'iPad.
struct HealthKitProvider: HealthDataProvider {
    private let store = HealthStoreBox()

    func isAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization() async throws {
        // Lecture seule. HealthKit ne dit jamais si la lecture est refusée : il renvoie alors des sommes vides.
        try await store.value.requestAuthorization(toShare: [], read: Set(HealthMetric.allCases.map(Self.type)))
    }

    func dailyTotals(_ metric: HealthMetric, days: [DateInterval]) async throws -> [Double?] {
        guard let first = days.first, let last = days.last else { return [] }
        let predicate = HKSamplePredicate.quantitySample(
            type: Self.type(metric),
            predicate: HKQuery.predicateForSamples(withStart: first.start, end: last.end, options: .strictStartDate)
        )
        // Une requête par mesure pour toute la semaine. La somme fusionne les sources (iPhone et montre)
        // sans compter deux fois. Les tranches d'un jour suivent le calendrier de l'appareil, réglé sur
        // Paris comme `TimeContext.paris` : minuit à minuit, 23 ou 25 h aux changements d'heure.
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: .cumulativeSum, anchorDate: first.start, intervalComponents: DateComponents(day: 1)
        )
        let collection: HKStatisticsCollection
        do {
            collection = try await descriptor.result(for: store.value)
        } catch let error as HKError where error.code == .errorNoData {
            return days.map { _ in nil }
        }
        let unit = Self.unit(metric)
        return days.map { collection.statistics(for: $0.start)?.sumQuantity()?.doubleValue(for: unit) }
    }

    private static func type(_ metric: HealthMetric) -> HKQuantityType {
        switch metric {
        case .steps: HKQuantityType(.stepCount)
        case .dietaryEnergy: HKQuantityType(.dietaryEnergyConsumed)
        case .activeEnergy: HKQuantityType(.activeEnergyBurned)
        }
    }

    private static func unit(_ metric: HealthMetric) -> HKUnit {
        metric == .steps ? .count() : .kilocalorie()
    }
}

/// HKHealthStore est sûr entre fils (documentation Apple) mais pas annoté `Sendable` partout.
private final class HealthStoreBox: @unchecked Sendable {
    let value = HKHealthStore()
}
