import Foundation
import Supabase
import UIKit

/// Changement reçu en temps réel sur une table.
struct SupabaseTableChange: Sendable {
    enum Kind: Sendable {
        case upsert(Data)
        case delete(UUID)
    }

    var table: String
    var kind: Kind
}

/// Service qui tient une copie locale de tables Supabase.
@MainActor
protocol SupabaseSyncing: AnyObject {
    var tables: [String] { get }
    /// Relit les lignes utiles (démarrage, reconnexion, retour au premier plan).
    func resync() async
    func apply(_ change: SupabaseTableChange)
    /// Session perdue : on oublie les données.
    func reset()
}

enum SupabaseServiceError: LocalizedError, Equatable {
    case notConfigured
    case signedOut
    case failure(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Supabase n'est pas configuré : renseigner l'URL et la clé dans Réglages > Supabase."
        case .signedOut: "Connexion à Supabase requise : Réglages > Supabase."
        case .failure(let message): message
        }
    }

    /// Message court en français pour une erreur de supabase-swift ou du réseau.
    static func describe(_ error: any Error) -> String {
        if let error = error as? SupabaseServiceError { return error.errorDescription ?? "Une erreur est survenue." }
        if let error = error as? ContractError { return error.errorDescription ?? "Données invalides." }
        if let error = error as? URLError {
            return error.code == .timedOut ? "Le service met trop de temps à répondre." : "Connexion impossible."
        }
        if let error = error as? AuthError {
            switch error.errorCode {
            case .invalidCredentials: return "E-mail ou mot de passe incorrect."
            case .overRequestRateLimit, .overEmailSendRateLimit: return "Trop de demandes, réessaie dans un instant."
            default: break
            }
            if case .sessionMissing = error { return "Session expirée." }
            return "Connexion refusée : \(error.message)"
        }
        if let error = error as? PostgrestError {
            switch error.code {
            case "23503": return ContractError.recipeNotFound.errorDescription ?? "Recette liée introuvable."
            case "42501": return "Accès refusé : ce compte n'est pas membre de Totem."
            case "PGRST301", "PGRST303": return "Session expirée."
            default: return "Réponse inattendue."
            }
        }
        if error is DecodingError { return "Réponse inattendue." }
        return "Une erreur est survenue."
    }
}

/// Client Supabase partagé par les services Live : session, temps réel et resynchronisation.
///
/// La session est rangée dans le trousseau par supabase-swift (`KeychainLocalStorage`) ;
/// Totem ne garde jamais le mot de passe.
@MainActor
@Observable
final class SupabaseBackend {
    static let tables = ["recipes", "shopping_items", "messages", "commands", "presence_events", "meal_ideas", "food_preferences"]

    private(set) var authState: AuthState = .signedOut
    private(set) var isRealtimeConnected = false
    /// Connecté mais absent de `members` : la RLS renvoie des listes vides.
    private(set) var isMissingMembership = false
    private(set) var lastSyncAt: Date?

    @ObservationIgnored let client: SupabaseClient
    @ObservationIgnored let clock: any AppClock
    @ObservationIgnored private var syncers: [any SupabaseSyncing] = []
    @ObservationIgnored private var authTask: Task<Void, Never>?
    @ObservationIgnored private var realtimeTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var channel: RealtimeChannelV2?
    @ObservationIgnored private var foregroundObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var isShutDown = false
    @ObservationIgnored private var isStarted = false

    init?(settings: SupabaseSettings, clock: any AppClock) {
        guard settings.isConfigured, let url = URL(string: settings.projectURL.trimmingCharacters(in: .whitespaces)) else { return nil }
        self.clock = clock
        client = SupabaseClient(
            supabaseURL: url,
            supabaseKey: settings.publishableKey.trimmingCharacters(in: .whitespaces),
            options: SupabaseClientOptions(
                auth: .init(storage: KeychainLocalStorage(service: "fr.piegelin.totem.supabase"),
                            emitLocalSessionAsInitialSession: true)
            )
        )
    }

    var isSignedIn: Bool {
        if case .signedIn = authState { return true }
        return false
    }

    func register(_ syncer: any SupabaseSyncing) {
        syncers.append(syncer)
    }

    /// Écoute la session (rangée dans le trousseau) puis le retour au premier plan.
    func start() {
        guard !isStarted, !isShutDown else { return }
        isStarted = true
        let changes = client.auth.authStateChanges
        authTask = Task { [weak self] in
            for await change in changes {
                guard let self, !Task.isCancelled else { return }
                await self.handleAuthChange(change.event, session: change.session)
            }
        }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.resyncAll() }
        }
    }

    func signIn(email: String, password: String) async {
        authState = .signingIn
        do {
            _ = try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            Log.supabase.info("Connexion à Supabase réussie")
        } catch {
            Log.supabase.error("Connexion à Supabase en échec : \(String(describing: error), privacy: .public)")
            authState = .failed(SupabaseServiceError.describe(error))
        }
    }

    func signOut() async {
        do {
            try await client.auth.signOut()
        } catch {
            Log.supabase.error("Déconnexion en échec : \(String(describing: error), privacy: .public)")
            // La session locale est effacée même si le serveur n'a pas répondu.
            try? await client.auth.signOut(scope: .local)
        }
        await sessionEnded()
    }

    /// Arrêt définitif, quand le domaine est reconstruit.
    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        authTask?.cancel()
        realtimeTasks.forEach { $0.cancel() }
        realtimeTasks = []
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
        let client = client
        Task { await client.removeAllChannels() }
        channel = nil
    }

    // MARK: Session

    private func handleAuthChange(_ event: AuthChangeEvent, session: Session?) async {
        guard !isShutDown else { return }
        switch event {
        case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
            guard let session else {
                authState = .signedOut
                return
            }
            if event == .initialSession, session.isExpired {
                // supabase-swift rafraîchit la session et émettra `tokenRefreshed` ou `signedOut`.
                authState = .signingIn
                return
            }
            let wasSignedIn = isSignedIn
            authState = .signedIn(email: session.user.email ?? "compte sans e-mail")
            if !wasSignedIn { await sessionStarted() }
        case .signedOut:
            await sessionEnded()
        default:
            break
        }
    }

    private func sessionStarted() async {
        Log.supabase.info("Session Supabase ouverte")
        await connectRealtime()
        // Abonné : la lecture part du passage à .subscribed. Sinon (temps réel bloqué), lire quand même.
        if !isRealtimeConnected { await resyncAll() }
    }

    private func sessionEnded() async {
        authState = .signedOut
        isMissingMembership = false
        realtimeTasks.forEach { $0.cancel() }
        realtimeTasks = []
        isRealtimeConnected = false
        if let channel {
            self.channel = nil
            await client.removeChannel(channel)
        }
        syncers.forEach { $0.reset() }
    }

    // MARK: Temps réel

    /// Un seul canal pour toutes les tables, celles de 0001 et de 0002 : les deux migrations doivent
    /// être appliquées. Abonnement après la connexion, pour que la RLS s'applique avec le jeton de la session.
    private func connectRealtime() async {
        guard channel == nil, !isShutDown else { return }
        let channel = client.channel("totem")
        self.channel = channel
        for table in Self.tables {
            let stream = channel.postgresChange(AnyAction.self, schema: "public", table: table)
            realtimeTasks.append(Task { [weak self] in
                for await action in stream {
                    guard let change = Self.change(from: action, table: table) else { continue }
                    self?.dispatch(change)
                }
            })
        }
        let statuses = channel.statusChange
        realtimeTasks.append(Task { [weak self] in
            for await status in statuses {
                guard let self else { return }
                let isSubscribed = status == .subscribed
                let wasSubscribed = self.isRealtimeConnected
                self.isRealtimeConnected = isSubscribed
                // Chaque abonnement, premier compris (réseau absent au démarrage, coupure, veille) :
                // relire ce que le temps réel n'a pas pu apporter.
                if isSubscribed, !wasSubscribed {
                    Log.supabase.info("Temps réel abonné, resynchronisation")
                    await self.resyncAll()
                }
            }
        })
        do {
            try await channel.subscribeWithError()
        } catch {
            Log.supabase.error("Abonnement temps réel en échec : \(String(describing: error), privacy: .public)")
        }
    }

    private nonisolated static func change(from action: AnyAction, table: String) -> SupabaseTableChange? {
        switch action {
        case .insert(let insert):
            guard let data = try? JSONEncoder().encode(insert.record) else { return nil }
            return SupabaseTableChange(table: table, kind: .upsert(data))
        case .update(let update):
            guard let data = try? JSONEncoder().encode(update.record) else { return nil }
            return SupabaseTableChange(table: table, kind: .upsert(data))
        case .delete(let delete):
            guard case .string(let text) = delete.oldRecord["id"], let id = UUID(uuidString: text) else { return nil }
            return SupabaseTableChange(table: table, kind: .delete(id))
        }
    }

    private func dispatch(_ change: SupabaseTableChange) {
        for syncer in syncers where syncer.tables.contains(change.table) {
            syncer.apply(change)
        }
    }

    func resyncAll() async {
        guard isSignedIn, !isShutDown else { return }
        await checkMembership()
        for syncer in syncers {
            await syncer.resync()
        }
        lastSyncAt = clock.now
    }

    private func checkMembership() async {
        do {
            let response = try await client.from("members").select("user_id").limit(1).execute()
            let rows = (try? JSONSerialization.jsonObject(with: response.data) as? [Any]) ?? []
            isMissingMembership = rows.isEmpty
            if rows.isEmpty { Log.supabase.error("Compte connecté absent de la table members") }
        } catch {
            Log.supabase.error("Lecture de members en échec : \(String(describing: error), privacy: .public)")
        }
    }
}
