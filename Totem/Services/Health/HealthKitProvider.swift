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

    func total(_ metric: HealthMetric, in interval: DateInterval) async throws -> Double? {
        let type = Self.type(metric)
        let predicate = HKSamplePredicate.quantitySample(
            type: type,
            predicate: HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        )
        // La somme d'une requête de statistiques fusionne les sources (iPhone et montre) sans compter deux fois.
        let descriptor = HKStatisticsQueryDescriptor(predicate: predicate, options: .cumulativeSum)
        do {
            return try await descriptor.result(for: store.value)?.sumQuantity()?.doubleValue(for: Self.unit(metric))
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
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
