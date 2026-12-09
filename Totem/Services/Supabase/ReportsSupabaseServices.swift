import Foundation
import Supabase

/// Échanges du lot Rapports avec Claude : mails importants résumés (`mail_digests`, migration 0005) et
/// rapports de la semaine et du mois déposés dans `daily_log` (0001).
@MainActor
protocol ReportsSupabaseService: TotemService {
    /// Mails déposés par Claude, tous statuts, les plus récents d'abord.
    var mailDigests: [MailDigest] { get }
    /// Vrai quand un rapport peut être déposé (Réel, connecté).
    var canDeposit: Bool { get }

    func start() async
    func stop()
    func refresh() async
    func setStatus(_ id: MailDigest.ID, _ status: MailDigestStatus) async throws
    func deposit(_ deposit: ReportDeposit) async throws
}

@MainActor
@Observable
final class DemoReportsSupabaseService: ReportsSupabaseService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let canDeposit = false
    private(set) var mailDigests: [MailDigest]

    init(clock: any AppClock, time: TimeContext) {
        mailDigests = Self.make(now: clock.now, time: time)
    }

    func start() async {}
    func stop() {}
    func refresh() async {}

    func setStatus(_ id: MailDigest.ID, _ status: MailDigestStatus) async throws {
        guard let index = mailDigests.firstIndex(where: { $0.id == id }) else { return }
        mailDigests[index].status = status
    }

    func deposit(_ deposit: ReportDeposit) async throws {}

    nonisolated static func make(now: Date, time: TimeContext) -> [MailDigest] {
        let today = time.startOfDay(now)
        return [
            MailDigest(id: UUID(uuidString: "6F1C2E40-0000-4000-8000-000000000001")!,
                       sender: "impots.gouv <ne-pas-repondre@dgfip.finances.gouv.fr>",
                       subject: "Votre avis de taxe foncière est disponible",
                       summary: "Avis 2026 de 1 214 €, prélèvement non activé pour ce montant.",
                       action: "Payer ou activer le prélèvement", dueOn: time.startOfDay(today, offsetDays: 6),
                       status: .todo, receivedAt: now.addingTimeInterval(-86_400), createdAt: now.addingTimeInterval(-80_000)),
            MailDigest(id: UUID(uuidString: "6F1C2E40-0000-4000-8000-000000000002")!,
                       sender: "Camille Roux <camille.roux@atelier-lumen.fr>",
                       subject: "Devis refonte du site : validation",
                       summary: "Camille attend ton accord sur le devis révisé pour lancer la maquette lundi.",
                       action: "Répondre au devis", dueOn: time.startOfDay(today, offsetDays: 1),
                       status: .todo, receivedAt: now.addingTimeInterval(-7200), createdAt: now.addingTimeInterval(-6000)),
            MailDigest(id: UUID(uuidString: "6F1C2E40-0000-4000-8000-000000000003")!,
                       sender: "SNCF Connect",
                       subject: "Rappel : échangez vos billets avant mercredi",
                       summary: "Le Toulouse-Paris du 23 décembre change d'horaire, échange gratuit possible.",
                       action: "Choisir un nouveau train", dueOn: nil,
                       status: .todo, receivedAt: now.addingTimeInterval(-3 * 86_400), createdAt: now.addingTimeInterval(-3 * 86_400)),
        ]
    }
}

@MainActor
@Observable
final class LiveReportsSupabaseService: ReportsSupabaseService, SupabaseSyncing {
    static let table = "mail_digests"
    /// Mails encore à traiter, plus quelques récents pour le décompte.
    static let readLimit = 30

    let mode = ServiceMode.live
    let tables = [LiveReportsSupabaseService.table]
    private(set) var mailDigests: [MailDigest] = []
    private(set) var lastError: String?
    @ObservationIgnored private let backend: SupabaseBackend?
    @ObservationIgnored private let time: TimeContext

    init(backend: SupabaseBackend?, time: TimeContext) {
        self.backend = backend
        self.time = time
        backend?.register(self)
    }

    var canDeposit: Bool {
        guard let backend else { return false }
        return backend.isSignedIn && !backend.isMissingMembership
    }

    var health: ServiceHealth {
        guard let backend else { return .notConfigured("Renseigner l'URL et la clé publishable dans Réglages, Avancé, Supabase.") }
        guard backend.isSignedIn else { return .notConfigured("Se connecter dans Réglages, Avancé, Supabase.") }
        if let lastError { return .degraded(lastError) }
        return .ok
    }

    func start() async {}

    func stop() {
        backend?.shutdown()
    }

    func refresh() async {
        await resync()
    }

    func resync() async {
        guard let backend, backend.isSignedIn else { return }
        do {
            let data = try await backend.client.from(Self.table).select().eq("status", value: MailDigestStatus.todo.rawValue)
                .order("created_at", ascending: false).limit(Self.readLimit).execute().data
            mailDigests = try SupabaseRowDecoding.decodeList(MailDigestRow.self, from: data, table: Self.table)
                .map { $0.model(time: time) }
            lastError = nil
        } catch {
            Log.supabase.error("Lecture des mails résumés en échec : \(String(describing: error), privacy: .public)")
            lastError = Self.describe(error)
        }
    }

    func apply(_ change: SupabaseTableChange) {
        switch change.kind {
        case .upsert(let data):
            do {
                let digest = try SupabaseRowDecoding.decode(MailDigestRow.self, from: data).model(time: time)
                mailDigests.removeAll { $0.id == digest.id }
                if digest.status == .todo { mailDigests.insert(digest, at: 0) }
            } catch {
                Log.supabase.error("Mail résumé ignoré : \(String(describing: error), privacy: .public)")
            }
        case .delete(let id):
            mailDigests.removeAll { $0.id == id }
        }
    }

    func reset() {
        mailDigests = []
        lastError = nil
    }

    func setStatus(_ id: MailDigest.ID, _ status: MailDigestStatus) async throws {
        guard let backend else { throw SupabaseServiceError.notConfigured }
        guard backend.isSignedIn else { throw SupabaseServiceError.signedOut }
        guard let index = mailDigests.firstIndex(where: { $0.id == id }) else { return }
        let previous = mailDigests
        mailDigests[index].status = status
        if status != .todo { mailDigests.remove(at: index) }
        do {
            try await backend.client.from(Self.table).update(MailDigestPatch(status: status), returning: .minimal)
                .eq("id", value: id.uuidString).execute()
        } catch {
            mailDigests = previous
            Log.supabase.error("Statut du mail non enregistré : \(String(describing: error), privacy: .public)")
            throw SupabaseServiceError.failure(Self.describe(error))
        }
    }

    func deposit(_ deposit: ReportDeposit) async throws {
        guard let backend else { throw SupabaseServiceError.notConfigured }
        guard backend.isSignedIn else { throw SupabaseServiceError.signedOut }
        do {
            try await backend.client.from("daily_log").insert(deposit, returning: .minimal).execute()
        } catch {
            throw SupabaseServiceError.failure(Self.describe(error))
        }
    }

    /// Table absente : la migration 0005 n'est pas appliquée.
    private static func describe(_ error: any Error) -> String {
        if let error = error as? PostgrestError, ["42P01", "PGRST205"].contains(error.code) {
            return "Table mail_digests absente : appliquer la migration 0005."
        }
        return SupabaseServiceError.describe(error)
    }
}
