import Foundation
import Supabase

/// Choix des réveils de demain, rangé dans `wake_alarm_choices` (migration 0006) pour le raccourci de l'iPhone.
@MainActor
protocol WakeAlarmsService: TotemService {
    /// Vrai quand un choix peut être enregistré (démo, ou Réel connecté).
    var canWrite: Bool { get }

    /// Choix enregistré pour ce jour, nil s'il n'y en a pas. Lève une erreur si la lecture échoue.
    func choice(for day: Date) async throws -> WakeAlarmChoice?
    func save(_ choice: WakeAlarmChoice) async throws
    /// Retire le choix d'un jour. Sert à rendre la main au défaut : la base refuse de repasser une ligne
    /// choisie par Erki en ligne par défaut par une simple mise à jour (migration 0006).
    func clear(_ day: Date) async throws
}

/// Démo : les choix restent en mémoire, rien ne part vers Supabase.
@MainActor
@Observable
final class DemoWakeAlarmsService: WakeAlarmsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let canWrite = true
    private(set) var choices: [Date: WakeAlarmChoice] = [:]
    @ObservationIgnored private let time: TimeContext

    init(time: TimeContext) {
        self.time = time
    }

    func choice(for day: Date) async throws -> WakeAlarmChoice? {
        choices[time.startOfDay(day)]
    }

    func save(_ choice: WakeAlarmChoice) async throws {
        choices[time.startOfDay(choice.day)] = choice
    }

    func clear(_ day: Date) async throws {
        choices.removeValue(forKey: time.startOfDay(day))
    }
}

@MainActor
@Observable
final class LiveWakeAlarmsService: WakeAlarmsService, SupabaseSyncing {
    static let table = "wake_alarm_choices"

    let mode = ServiceMode.live
    // Pas de temps réel : seul Totem écrit dans la table, il n'a rien à apprendre d'ailleurs.
    let tables: [String] = []
    private(set) var lastError: String?
    @ObservationIgnored private let backend: SupabaseBackend?
    @ObservationIgnored private let time: TimeContext

    init(backend: SupabaseBackend?, time: TimeContext) {
        self.backend = backend
        self.time = time
        backend?.register(self)
    }

    var canWrite: Bool {
        guard let backend else { return false }
        return backend.isSignedIn && !backend.isMissingMembership
    }

    var health: ServiceHealth {
        guard let backend else { return .notConfigured("Renseigner l'URL et la clé publishable dans Réglages, Avancé, Supabase.") }
        guard backend.isSignedIn else { return .notConfigured("Se connecter dans Réglages, Avancé, Supabase.") }
        if let lastError { return .degraded(lastError) }
        return .ok
    }

    func resync() async {}
    func apply(_ change: SupabaseTableChange) {}

    func reset() {
        lastError = nil
    }

    func choice(for day: Date) async throws -> WakeAlarmChoice? {
        let backend = try signedInBackend()
        do {
            let data = try await backend.client.from(Self.table).select()
                .eq("day", value: HouseLogRules.dayKey(day, time: time)).limit(1).execute().data
            let rows = try SupabaseRowDecoding.decodeList(WakeAlarmChoiceRow.self, from: data, table: Self.table)
            lastError = nil
            return rows.first?.model(time: time)
        } catch {
            Log.supabase.error("Lecture des réveils en échec : \(String(describing: error), privacy: .public)")
            let message = Self.describe(error)
            lastError = message
            throw SupabaseServiceError.failure(message)
        }
    }

    func save(_ choice: WakeAlarmChoice) async throws {
        let backend = try signedInBackend()
        do {
            try await backend.client.from(Self.table)
                .upsert(WakeAlarmChoiceRow(choice, time: time), onConflict: "day", returning: .minimal).execute()
            lastError = nil
        } catch {
            Log.supabase.error("Réveils non enregistrés : \(String(describing: error), privacy: .public)")
            let message = Self.describe(error)
            lastError = message
            throw SupabaseServiceError.failure(message)
        }
    }

    func clear(_ day: Date) async throws {
        let backend = try signedInBackend()
        do {
            try await backend.client.from(Self.table).delete(returning: .minimal)
                .eq("day", value: HouseLogRules.dayKey(day, time: time)).execute()
            lastError = nil
        } catch {
            Log.supabase.error("Réveils non effacés : \(String(describing: error), privacy: .public)")
            let message = Self.describe(error)
            lastError = message
            throw SupabaseServiceError.failure(message)
        }
    }

    private func signedInBackend() throws -> SupabaseBackend {
        guard let backend else { throw SupabaseServiceError.notConfigured }
        guard backend.isSignedIn else { throw SupabaseServiceError.signedOut }
        return backend
    }

    /// Table absente : la migration 0006 n'est pas appliquée.
    private static func describe(_ error: any Error) -> String {
        if let error = error as? PostgrestError, ["42P01", "PGRST205"].contains(error.code) {
            return "Table wake_alarm_choices absente : appliquer la migration 0006."
        }
        return SupabaseServiceError.describe(error)
    }
}
