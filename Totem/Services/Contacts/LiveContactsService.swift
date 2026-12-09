import Contacts
import Foundation

enum ContactsAuthorization: Sendable, Equatable {
    case notDetermined, denied, authorized
}

/// Source des anniversaires : le framework Contacts sur l'iPad, une liste fixe dans les tests.
protocol BirthdaySource: Sendable {
    func authorization() -> ContactsAuthorization
    func requestAccess() async -> Bool
    func birthdays() async throws -> [ContactBirthday]
    /// Signal à chaque modification du carnet (ajout, anniversaire corrigé, synchronisation iCloud).
    func changes() -> AsyncStream<Void>
}

struct ContactsFrameworkSource: BirthdaySource {
    func authorization() -> ContactsAuthorization {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined: .notDetermined
        case .authorized: .authorized
        // Accès limité (iOS 18) : seuls les contacts partagés sont lus.
        case .denied, .restricted: .denied
        default: .authorized
        }
    }

    func requestAccess() async -> Bool {
        do {
            return try await CNContactStore().requestAccess(for: .contacts)
        } catch {
            Log.calendar.error("Accès aux contacts refusé : \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let token = NotificationCenter.default.addObserver(forName: .CNContactStoreDidChange, object: nil, queue: .main) { _ in
            continuation.yield()
        }
        let observer = ObserverToken(value: token)
        continuation.onTermination = { _ in NotificationCenter.default.removeObserver(observer.value) }
        return stream
    }

    /// Parcours complet du carnet, hors du main actor.
    func birthdays() async throws -> [ContactBirthday] {
        let keys: [any CNKeyDescriptor] = [
            CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey,
            CNContactOrganizationNameKey, CNContactBirthdayKey,
        ].map { $0 as NSString }
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.unifyResults = true
        var result: [ContactBirthday] = []
        try CNContactStore().enumerateContacts(with: request) { contact, _ in
            guard let birthday = contact.birthday, let month = birthday.month, let day = birthday.day,
                  month != NSDateComponentUndefined, day != NSDateComponentUndefined else { return }
            let name = [contact.givenName, contact.familyName].joined(separator: " ").nonEmptyTrimmed
                ?? contact.nickname.nonEmptyTrimmed
                ?? contact.organizationName.nonEmptyTrimmed
                ?? "Sans nom"
            let year = birthday.year.flatMap { $0 == NSDateComponentUndefined ? nil : $0 }
            result.append(ContactBirthday(id: contact.identifier, name: name, month: month, day: day, year: year))
        }
        return result
    }
}

/// Anniversaires du carnet d'adresses de l'iPad.
@MainActor
@Observable
final class LiveContactsService: ContactsService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var authorization: ContactsAuthorization
    private var contacts: [ContactBirthday] = []
    @ObservationIgnored private var hasAsked = false
    @ObservationIgnored private var changesTask: Task<Void, Never>?

    private let source: any BirthdaySource
    private let clock: any AppClock
    private let time: TimeContext

    init(source: any BirthdaySource, clock: any AppClock, time: TimeContext) {
        self.source = source
        self.clock = clock
        self.time = time
        authorization = source.authorization()
    }

    /// Recalculé à chaque lecture : « Demain » devient « Aujourd'hui » à minuit sans relire le carnet.
    var upcomingBirthdays: [Birthday] {
        BirthdayRules.upcoming(contacts, now: clock.now, time: time)
    }

    func birthdays(withinDays days: Int) -> [Birthday] {
        BirthdayRules.upcoming(contacts, now: clock.now, time: time, withinDays: days)
    }

    func requestAccess() async {
        _ = await source.requestAccess()
        await refresh()
    }

    func refresh() async {
        observeChanges()
        authorization = source.authorization()
        switch authorization {
        case .notDetermined:
            health = .notConfigured("Autoriser l'accès aux contacts pour voir les anniversaires.")
            // Première ouverture : la demande part seule, sans bloquer le démarrage.
            if !hasAsked {
                hasAsked = true
                Task { await self.requestAccess() }
            }
            return
        case .denied:
            contacts = []
            health = .unavailable("Accès aux contacts refusé : à autoriser dans Réglages de l'iPad, Totem, Contacts.")
            return
        case .authorized:
            break
        }
        do {
            contacts = try await source.birthdays()
            health = .ok
            Log.calendar.info("Anniversaires lus : \(self.contacts.count) contacts")
        } catch {
            health = .unavailable("Contacts illisibles.")
            Log.calendar.error("Contacts illisibles : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func observeChanges() {
        guard changesTask == nil else { return }
        let changes = source.changes()
        changesTask = Task { [weak self] in
            for await _ in changes {
                guard let self else { return }
                await self.refresh()
            }
        }
    }
}
