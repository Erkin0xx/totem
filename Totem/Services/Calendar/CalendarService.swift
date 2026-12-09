import Foundation

@MainActor
protocol CalendarService: TotemService {
    var authorization: CalendarAuthorization { get }
    /// Événements du jour et du lendemain matin, triés, déjà marqués `isPartner`.
    var events: [CalendarEvent] { get }
    var calendars: [CalendarInfo] { get }
    /// Compte les relectures du magasin (changement dans un calendrier, passage périodique) : la bande de la
    /// semaine de l'accueil relit ses sept jours quand il change.
    var revision: Int { get }

    func start() async
    func stop()
    func requestAccess() async
    func refresh() async

    func events(in interval: DateInterval) async -> [CalendarEvent]
    /// Statuts RTT, CP, JTT, Limoges trouvés dans les calendriers (sauf celui de sa copine).
    func dayStatuses(in interval: DateInterval) async -> [DayStatus]
    /// Crée un événement « toute la journée » dans le calendrier « Totem » (créé au besoin).
    func setStatus(_ kind: DayStatusKind, days: DateInterval) async throws
    /// Supprime l'événement, seulement s'il a été créé par Totem.
    func removeStatus(_ status: DayStatus) async throws
}

extension CalendarService {
    var revision: Int { 0 }
}

enum CalendarError: LocalizedError {
    case notAuthorized
    case notOwnedByTotem
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized: "L'agenda n'est pas encore relié."
        case .notOwnedByTotem: "Ce statut n'a pas été posé par Totem."
        case .saveFailed(let reason): "Le statut n'a pas pu être enregistré : \(reason)"
        }
    }
}
