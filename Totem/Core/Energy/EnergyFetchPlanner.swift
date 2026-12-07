import Foundation

/// Jours déjà reçus de Conso API, gardés sur l'iPad : la veille ne change plus une fois publiée.
struct EnergyCache: Codable, Equatable, Sendable {
    /// PRM des données en cache : un autre PRM repart de zéro.
    var prm: String = ""
    var days: [EnergyDay] = []
    /// Courbe de charge vide alors que le total journalier existe : collecte horaire non activée.
    var curveUnavailableSince: Date?
    var updatedAt: Date?

    static let retentionDays = 21

    init(prm: String = "") {
        self.prm = prm
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        prm = c.value(.prm, default: "")
        days = c.value(.days, default: [])
        curveUnavailableSince = c.value(.curveUnavailableSince, default: nil)
        updatedAt = c.value(.updatedAt, default: nil)
    }

    func day(_ date: Date) -> EnergyDay? {
        days.first { $0.date == date }
    }

    /// Une journée reçue remplace l'ancienne si elle donne un total au moins aussi sûr :
    /// courbe complète, puis total journalier, puis courbe partielle (la moins trouée).
    mutating func merge(_ incoming: [EnergyDay], now: Date, time: TimeContext) {
        for day in incoming {
            if let index = days.firstIndex(where: { $0.date == day.date }) {
                let current = days[index]
                let better = Self.rank(day) > Self.rank(current)
                    || (Self.rank(day) == Self.rank(current) && day.missingSlots <= current.missingSlots)
                if better { days[index] = day }
            } else {
                days.append(day)
            }
        }
        let cutoff = time.startOfDay(now, offsetDays: -Self.retentionDays)
        days = days.filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
        updatedAt = now
    }

    private static func rank(_ day: EnergyDay) -> Int {
        switch (day.hasCurve, day.isComplete) {
        case (true, true): 2
        case (false, _): 1
        case (true, false): 0
        }
    }

    func usesDailyFallback(now: Date) -> Bool {
        guard let since = curveUnavailableSince else { return false }
        return now.timeIntervalSince(since) < EnergyFetchPolicy.curveRecheckInterval
    }
}

/// Appels du jour, gardés sur l'iPad pour qu'un redémarrage ne relance pas tout.
struct EnergyRequestLedger: Codable, Equatable, Sendable {
    /// Minuit du jour compté, à Paris.
    var day: Date?
    var requests = 0
    /// Tentatives automatiques pour la veille faites après l'heure de publication.
    var attempts = 0
    var referenceTried = false
    var lastAttemptAt: Date?
    /// Erreur qui ne se règle pas en réessayant (jeton refusé, IP bloquée) : plus d'appel ce jour-là.
    var halted: String?
    /// Empreinte du jeton et du PRM : les changer lève l'arrêt.
    var configFingerprint: String?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = c.value(.day, default: nil)
        requests = c.value(.requests, default: 0)
        attempts = c.value(.attempts, default: 0)
        referenceTried = c.value(.referenceTried, default: false)
        lastAttemptAt = c.value(.lastAttemptAt, default: nil)
        halted = c.value(.halted, default: nil)
        configFingerprint = c.value(.configFingerprint, default: nil)
    }

    /// Nouveau jour : compteurs à zéro. Nouvelle configuration : on peut réessayer, le budget reste.
    /// Une horloge qui recule ne rend pas le budget de la veille.
    mutating func roll(today: Date, fingerprint: String) {
        if day.map({ today > $0 }) ?? true {
            day = today
            requests = 0
            attempts = 0
            referenceTried = false
            lastAttemptAt = nil
            halted = nil
        }
        if configFingerprint != fingerprint {
            configFingerprint = fingerprint
            attempts = 0
            referenceTried = false
            halted = nil
        }
    }
}

/// Règles d'appel fixées par Conso API : une requête par jour et par PRM suffit, deux ou trois
/// au plus en comptant les nouvelles tentatives ; données publiées vers 8 h, parfois 10 h ;
/// rien à 10 h, réessayer l'après-midi puis attendre le lendemain ; éviter les heures rondes.
enum EnergyFetchPolicy {
    /// Plafond strict, tests de connexion compris. Usuel : 1 par jour, 2 le premier jour.
    static let dailyRequestCap = 4
    static let morning = WallClock(hour: 8, minute: 0)
    static let afternoon = WallClock(hour: 13, minute: 0)
    /// Au-delà, la seconde tentative attend le lendemain.
    static let lastRetry = WallClock(hour: 20, minute: 0)
    /// Écart minimal entre deux tentatives automatiques.
    static let retryGap: TimeInterval = 3 * 3600
    /// Décalage aléatoire ajouté aux heures d'appel, en minutes.
    static let jitterRange = 7..<53
    /// Longueur maximale d'une courbe de charge par appel.
    static let loadCurveDays = 7
    /// Sans courbe de charge, on vérifie chaque semaine si elle a été activée.
    static let curveRecheckInterval: TimeInterval = 7 * 86_400
}

enum EnergyRoute: String, Sendable, Codable {
    case loadCurve = "courbe_de_charge_consommation"
    case daily = "consommation_quotidienne"
}

struct EnergyFetchRequest: Equatable, Sendable {
    var route: EnergyRoute
    /// Premier jour demandé (minuit à Paris).
    var start: Date
    /// Jour suivant le dernier jour demandé : borne exclusive de Conso API.
    var end: Date
    /// Demande du seul jour de comparaison.
    var isReference = false
}

enum EnergyWaitReason: Equatable, Sendable {
    case upToDate
    case notYetPublished
    case dailyLimit
    case halted(String)
}

enum EnergyFetchDecision: Equatable, Sendable {
    case fetch([EnergyFetchRequest], countsAsAttempt: Bool)
    case wait(until: Date, reason: EnergyWaitReason)
}

enum EnergyFetchPlanner {
    static func decide(
        now: Date,
        cache: EnergyCache,
        ledger: EnergyRequestLedger,
        jitterMinutes: Int,
        time: TimeContext
    ) -> EnergyFetchDecision {
        let today = time.startOfDay(now)
        let yesterday = time.startOfDay(now, offsetDays: -1)
        let reference = time.startOfDay(yesterday, offsetDays: -7)
        let tomorrowMorning = time.date(on: time.startOfDay(now, offsetDays: 1), at: EnergyFetchPolicy.morning)
            .addingTimeInterval(Double(jitterMinutes) * 60)

        if let halted = ledger.halted {
            return .wait(until: tomorrowMorning, reason: .halted(halted))
        }

        let needsYesterday = !(cache.day(yesterday)?.isComplete ?? false)
        let needsReference = cache.day(reference) == nil && !ledger.referenceTried
        guard needsYesterday || needsReference else {
            return .wait(until: tomorrowMorning, reason: .upToDate)
        }
        guard ledger.requests < EnergyFetchPolicy.dailyRequestCap else {
            return .wait(until: tomorrowMorning, reason: .dailyLimit)
        }

        guard needsYesterday else {
            return .fetch([referenceRequest(reference, cache: cache, now: now, time: time)], countsAsAttempt: false)
        }

        let requests = windowRequests(today: today, reference: reference, needsReference: needsReference,
                                      cache: cache, now: now, time: time)
        let morning = time.date(on: today, at: EnergyFetchPolicy.morning).addingTimeInterval(Double(jitterMinutes) * 60)
        let afternoon = time.date(on: today, at: EnergyFetchPolicy.afternoon).addingTimeInterval(Double(jitterMinutes) * 60)

        if now < morning {
            // Premier lancement de nuit : un appel tout de suite remplit les jours précédents.
            if cache.days.isEmpty && ledger.requests == 0 {
                return .fetch(requests, countsAsAttempt: false)
            }
            return .wait(until: morning, reason: .notYetPublished)
        }
        switch ledger.attempts {
        case 0:
            return .fetch(requests, countsAsAttempt: true)
        case 1:
            let gap = ledger.lastAttemptAt.map { $0.addingTimeInterval(EnergyFetchPolicy.retryGap) } ?? afternoon
            let due = max(afternoon, gap)
            guard due <= time.date(on: today, at: EnergyFetchPolicy.lastRetry) else {
                return .wait(until: tomorrowMorning, reason: .notYetPublished)
            }
            return now < due ? .wait(until: due, reason: .notYetPublished) : .fetch(requests, countsAsAttempt: true)
        default:
            return .wait(until: tomorrowMorning, reason: .notYetPublished)
        }
    }

    /// Une semaine de courbe de charge (veille comprise) ; le jour de comparaison, une semaine
    /// avant la veille, tombe juste en dehors et ne se demande qu'une fois s'il manque.
    /// Sans courbe de charge, un seul appel journalier couvre les deux.
    static func windowRequests(today: Date, reference: Date, needsReference: Bool,
                               cache: EnergyCache, now: Date, time: TimeContext) -> [EnergyFetchRequest] {
        if cache.usesDailyFallback(now: now) {
            return [EnergyFetchRequest(route: .daily, start: reference, end: today)]
        }
        var requests = [EnergyFetchRequest(
            route: .loadCurve,
            start: time.startOfDay(today, offsetDays: -EnergyFetchPolicy.loadCurveDays),
            end: today
        )]
        if needsReference {
            requests.append(referenceRequest(reference, cache: cache, now: now, time: time))
        }
        return requests
    }

    static func referenceRequest(_ reference: Date, cache: EnergyCache, now: Date, time: TimeContext) -> EnergyFetchRequest {
        EnergyFetchRequest(
            route: cache.usesDailyFallback(now: now) ? .daily : .loadCurve,
            start: reference,
            end: time.startOfDay(reference, offsetDays: 1),
            isReference: true
        )
    }
}

enum EnergyInput {
    /// PRM : 14 chiffres, espaces tolérés à la saisie.
    static func normalizedPRM(_ text: String) -> String? {
        let digits = text.filter { !$0.isWhitespace }
        guard digits.count == 14, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return digits
    }

    /// Prix du kWh saisi à la française (« 0,2016 ») ou à l'anglaise ; entre 0 et 5 euros.
    static func price(_ text: String) -> Double? {
        let cleaned = text
            .replacingOccurrences(of: "€", with: "")
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value > 0, value < 5 else { return nil }
        return value
    }
}
