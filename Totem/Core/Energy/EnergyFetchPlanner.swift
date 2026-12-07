import Foundation

/// Jours déjà reçus de Conso API, gardés sur l'iPad : la veille ne change plus une fois publiée.
struct EnergyCache: Codable, Equatable, Sendable {
    /// PRM des données en cache : un autre PRM repart de zéro.
    var prm: String = ""
    var days: [EnergyDay] = []
    /// Courbe de charge vide alors que le total journalier existe : collecte horaire non activée.
    var curveUnavailableSince: Date?
    /// Courbe et total journalier vides sur une semaine : aucune donnée pour ce PRM (consentement
    /// tout récent). On ne sonde plus alors qu'une fois par jour.
    var noDataSince: Date?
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
        noDataSince = c.value(.noDataSince, default: nil)
        updatedAt = c.value(.updatedAt, default: nil)
    }

    func day(_ date: Date) -> EnergyDay? {
        days.first { $0.date == date }
    }

    /// Une journée reçue remplace l'ancienne si elle donne un total au moins aussi sûr :
    /// courbe complète, puis total journalier, puis courbe partielle (la moins trouée).
    mutating func merge(_ incoming: [EnergyDay], now: Date, time: TimeContext) {
        guard !incoming.isEmpty else { return }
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
        noDataSince = nil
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

    /// Le jour de comparaison ne se demande que si le jour suivant est connu : sinon il précède
    /// très probablement la première donnée (courbe activée depuis peu).
    func allowsReference(_ reference: Date, now: Date, time: TimeContext) -> Bool {
        usesDailyFallback(now: now) || day(time.startOfDay(reference, offsetDays: 1)) != nil
    }
}

/// Appels du jour, relus dans le stockage avant chaque appel : deux instances du service
/// partagent le même budget, et un redémarrage ne relance pas tout.
struct EnergyRequestLedger: Codable, Equatable, Sendable {
    /// Minuit du jour compté, à Paris.
    var day: Date?
    var requests = 0
    /// Tentatives pour la veille, automatiques ou par le bouton Tester.
    var attempts = 0
    var referenceTried = false
    var lastAttemptAt: Date?
    /// Repli sur le total journalier déjà tenté ce jour-là.
    var dailyFallbackTried = false
    /// Une réponse 200 reçue ce jour-là : le bouton Tester répond alors avec le cache.
    var succeededToday = false
    /// Erreur qui ne se règle pas en réessayant (jeton refusé) : plus d'appel ce jour-là.
    var halted: String?
    /// IP bloquée par Conso API : plus d'appel avant cette date, d'un jour sur l'autre.
    var blockedUntil: Date?
    /// Empreinte du jeton et du PRM : les changer lève l'arrêt et le blocage.
    var configFingerprint: String?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = c.value(.day, default: nil)
        requests = c.value(.requests, default: 0)
        attempts = c.value(.attempts, default: 0)
        referenceTried = c.value(.referenceTried, default: false)
        lastAttemptAt = c.value(.lastAttemptAt, default: nil)
        dailyFallbackTried = c.value(.dailyFallbackTried, default: false)
        succeededToday = c.value(.succeededToday, default: false)
        halted = c.value(.halted, default: nil)
        blockedUntil = c.value(.blockedUntil, default: nil)
        configFingerprint = c.value(.configFingerprint, default: nil)
    }

    /// Nouveau jour : compteurs à zéro. Nouvelle configuration : on peut réessayer, le budget reste.
    /// Une horloge qui recule ne rend pas le budget de la veille.
    mutating func roll(today: Date, fingerprint: String) {
        if day.map({ today > $0 }) ?? true {
            day = today
            requests = 0
            resetAttempts()
        }
        if configFingerprint != fingerprint {
            configFingerprint = fingerprint
            resetAttempts()
            blockedUntil = nil
        }
    }

    private mutating func resetAttempts() {
        attempts = 0
        referenceTried = false
        lastAttemptAt = nil
        dailyFallbackTried = false
        succeededToday = false
        halted = nil
    }
}

/// Règles d'appel fixées par Conso API : une requête par jour et par PRM suffit, deux ou trois
/// au plus en comptant les nouvelles tentatives ; données publiées vers 8 h, parfois 10 h ;
/// rien à 10 h, réessayer l'après-midi puis attendre le lendemain ; éviter les heures rondes.
/// Un abus fait bloquer l'adresse IP de la maison, sans recours.
enum EnergyFetchPolicy {
    /// Plafond strict, bouton Tester compris. Usuel : 1 par jour, 2 au plus.
    static let dailyRequestCap = 3
    static let morning = WallClock(hour: 8, minute: 0)
    static let afternoon = WallClock(hour: 13, minute: 0)
    /// Au-delà, la seconde tentative attend le lendemain.
    static let lastRetry = WallClock(hour: 20, minute: 0)
    /// Écart minimal entre deux tentatives.
    static let retryGap: TimeInterval = 3 * 3600
    /// Décalage aléatoire ajouté aux heures d'appel, en minutes.
    static let jitterRange = 7..<53
    /// Longueur maximale d'une courbe de charge par appel.
    static let loadCurveDays = 7
    /// Sans courbe de charge, on vérifie chaque semaine si elle a été activée.
    static let curveRecheckInterval: TimeInterval = 7 * 86_400
    /// Après un blocage de l'IP par Conso API.
    static let blockPause: TimeInterval = 7 * 86_400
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
    case noData
    case dailyLimit
    case halted(String)
    case blocked(until: Date)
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
        let jitter = Double(jitterMinutes) * 60
        let tomorrowMorning = time.date(on: time.startOfDay(now, offsetDays: 1), at: EnergyFetchPolicy.morning)
            .addingTimeInterval(jitter)
        let morning = time.date(on: today, at: EnergyFetchPolicy.morning).addingTimeInterval(jitter)

        if let until = ledger.blockedUntil, now < until {
            return .wait(until: until, reason: .blocked(until: until))
        }
        if let halted = ledger.halted {
            return .wait(until: tomorrowMorning, reason: .halted(halted))
        }

        if cache.noDataSince != nil {
            // Rien pour ce PRM : une seule sonde par jour, sur le total journalier, qui existe
            // avec ou sans courbe de charge.
            guard ledger.attempts == 0 else { return .wait(until: tomorrowMorning, reason: .noData) }
            guard ledger.requests < EnergyFetchPolicy.dailyRequestCap else {
                return .wait(until: tomorrowMorning, reason: .dailyLimit)
            }
            guard now >= morning else { return .wait(until: morning, reason: .noData) }
            return .fetch([probeRequest(today: today, reference: reference)], countsAsAttempt: true)
        }

        let needsYesterday = !(cache.day(yesterday)?.isComplete ?? false)
        let needsReference = cache.day(reference) == nil && !ledger.referenceTried
        let referenceOnly = needsReference && cache.allowsReference(reference, now: now, time: time)
        guard needsYesterday || referenceOnly else {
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
        let afternoon = time.date(on: today, at: EnergyFetchPolicy.afternoon).addingTimeInterval(jitter)
        guard now >= morning else { return .wait(until: morning, reason: .notYetPublished) }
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
    /// avant la veille, tombe juste en dehors et ne se demande qu'une fois s'il manque, après la
    /// semaine et seulement si celle-ci l'autorise (voir `EnergyCache.allowsReference`).
    /// Sans courbe de charge, un seul appel journalier couvre les deux.
    static func windowRequests(today: Date, reference: Date, needsReference: Bool,
                               cache: EnergyCache, now: Date, time: TimeContext) -> [EnergyFetchRequest] {
        if cache.noDataSince != nil {
            return [probeRequest(today: today, reference: reference)]
        }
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

    static func probeRequest(today: Date, reference: Date) -> EnergyFetchRequest {
        EnergyFetchRequest(route: .daily, start: reference, end: today)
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
