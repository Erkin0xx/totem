import Foundation

/// Passages d'un couple ligne et direction à un arrêt, prêts à afficher.
struct TransitGroup: Equatable, Sendable, Identifiable {
    var stopId: String
    var stopName: String
    var line: TransitLine
    var destinationName: String
    var departures: [TransitDeparture]

    var id: String { "\(stopId)|\(line.id)|\(destinationName)" }

    /// Horaires tous réestimés, tous théoriques, ou un mélange.
    var realTimeKind: TransitRealTimeKind {
        let flags = Set(departures.map(\.isRealTime))
        if flags == [true] { return .realTime }
        if flags == [false] { return .theoretical }
        return .mixed
    }
}

enum TransitRealTimeKind: Equatable, Sendable {
    case realTime, theoretical, mixed
}

enum TransitRules {
    /// Un passage reste affiché 30 s après son heure : le métro peut être encore à quai.
    static let pastTolerance: TimeInterval = 30
    static let departuresPerGroup = 3

    /// Regroupe par arrêt, ligne et direction, dans l'ordre des arrêts réglés puis des lignes :
    /// une mise en page stable se lit mieux de loin qu'un tri qui bouge à chaque passage.
    static func groups(_ departures: [TransitDeparture], stops: [TransitStopChoice], now: Date,
                       limit: Int = departuresPerGroup) -> [TransitGroup] {
        let upcoming = departures.filter { $0.date.timeIntervalSince(now) >= -pastTolerance }
        var groups: [String: TransitGroup] = [:]
        for departure in upcoming.sorted(by: { $0.date < $1.date }) {
            guard isWanted(departure, stops: stops) else { continue }
            let key = "\(departure.stopId)|\(departure.routeKey)"
            if groups[key] == nil {
                groups[key] = TransitGroup(stopId: departure.stopId, stopName: departure.stopName, line: departure.line,
                                           destinationName: departure.destinationName, departures: [])
            }
            if groups[key]!.departures.count < limit {
                groups[key]!.departures.append(departure)
            }
        }
        let stopOrder = Dictionary(stops.enumerated().map { ($1.stop.id, $0) }, uniquingKeysWith: { first, _ in first })
        return groups.values.sorted { a, b in
            let sa = stopOrder[a.stopId] ?? Int.max
            let sb = stopOrder[b.stopId] ?? Int.max
            if sa != sb { return sa < sb }
            if let order = lineOrder(a.line, b.line) { return order }
            return a.destinationName.localizedStandardCompare(b.destinationName) == .orderedAscending
        }
    }

    /// Ordre naturel des lignes : métro (A, B, C), tram (T1, T2), puis bus par numéro. Nil si égales.
    static func lineOrder(_ a: TransitLine, _ b: TransitLine) -> Bool? {
        guard a.shortName != b.shortName else { return nil }
        let ra = lineRank(a.shortName)
        let rb = lineRank(b.shortName)
        if ra != rb { return ra < rb }
        return a.shortName.localizedStandardCompare(b.shortName) == .orderedAscending
    }

    private static func lineRank(_ shortName: String) -> Int {
        let name = shortName.uppercased()
        if name.count == 1, name.first?.isLetter == true { return 0 }
        if name.hasPrefix("T"), name.dropFirst().allSatisfy(\.isNumber), name.count > 1 { return 1 }
        return 2
    }

    /// Un arrêt sans couple choisi montre tout ; sinon seulement les couples choisis.
    /// Un passage d'un arrêt qui n'est plus réglé est écarté.
    static func isWanted(_ departure: TransitDeparture, stops: [TransitStopChoice]) -> Bool {
        guard let choice = stops.first(where: { $0.stop.id == departure.stopId }) else { return stops.isEmpty }
        guard !choice.routes.isEmpty else { return true }
        return choice.routes.contains { route in
            route.line.id == departure.line.id
                && (route.destinationId.isEmpty || departure.destinationId.isEmpty
                    ? route.destinationName == departure.destinationName
                    : route.destinationId == departure.destinationId)
        }
    }

    /// Minutes entières avant le passage, arrondies vers le bas, jamais négatives.
    static func minutesUntil(_ date: Date, now: Date) -> Int {
        max(0, Int((date.timeIntervalSince(now) / 60).rounded(.down)))
    }

    /// Passage dans moins d'une minute, en tête de ligne. Seule source du mot pour Trajets et l'accueil ;
    /// en minuscule au milieu d'une phrase (`countdown`, `shortCountdown`).
    static let imminentLabel = "Imminent"

    /// « imminent », « dans 3 min », puis l'heure seule au-delà d'une heure.
    static func countdown(_ date: Date, now: Date, format: FrenchFormat) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds < 60 { return imminentLabel.lowercased() }
        let minutes = minutesUntil(date, now: now)
        if minutes >= 60 { return "à \(format.clock(date))" }
        return "dans \(minutes) min"
    }

    /// Prochain passage en grand sur la page Trajets : le chiffre seul, l'unité à part en plus petit
    /// (« 3 » et « min »), l'heure sans unité au-delà d'une heure, « Imminent » sous la minute.
    static func countdownParts(_ date: Date, now: Date, format: FrenchFormat) -> (value: String, unit: String?) {
        if date.timeIntervalSince(now) < 60 { return (imminentLabel, nil) }
        let minutes = minutesUntil(date, now: now)
        return minutes >= 60 ? (format.clock(date), nil) : ("\(minutes)", "min")
    }

    /// Version courte pour les passages suivants : « 3 min », « 14:05 ».
    static func shortCountdown(_ date: Date, now: Date, format: FrenchFormat) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds < 60 { return imminentLabel.lowercased() }
        let minutes = minutesUntil(date, now: now)
        return minutes >= 60 ? format.clock(date) : "\(minutes) min"
    }

    // MARK: Perturbations

    /// Messages qui concernent les lignes suivies, plus les messages globaux importants (grève,
    /// neige). Importants d'abord.
    static func relevantDisruptions(_ disruptions: [TransitDisruption], lines: [TransitLine]) -> [TransitDisruption] {
        let ids = Set(lines.map(\.id).filter { !$0.isEmpty })
        let names = Set(lines.map { $0.shortName.uppercased() }.filter { !$0.isEmpty })
        let kept = disruptions.filter { message in
            let touchesLine = message.lines.contains { line in
                (!line.id.isEmpty && ids.contains(line.id)) || (!line.shortName.isEmpty && names.contains(line.shortName.uppercased()))
            }
            if touchesLine { return true }
            return message.lines.isEmpty && message.scope != "line" && message.importance == .important
        }
        var seen = Set<String>()
        return kept.filter { seen.insert($0.id).inserted }.sorted { a, b in
            if a.importance != b.importance { return a.importance == .important }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// Lignes suivies : celles choisies dans les Réglages et celles vues dans les passages.
    static func followedLines(stops: [TransitStopChoice], departures: [TransitDeparture]) -> [TransitLine] {
        var seen = Set<String>()
        let chosen = stops.flatMap { $0.routes.map(\.line) }
        let wanted = departures.filter { isWanted($0, stops: stops) }.map(\.line)
        return (chosen + wanted).filter { seen.insert($0.id.isEmpty ? $0.shortName : $0.id).inserted }
    }

    // MARK: Requête

    /// Paramètre `stopsList` : `SA`, ou un élément `SA|line|SA_destination` par couple choisi.
    static func stopsList(_ stops: [TransitStopChoice]) -> String {
        stops.flatMap { choice -> [String] in
            guard !choice.routes.isEmpty else { return [choice.stop.id] }
            return choice.routes.map { route in
                route.destinationId.isEmpty ? "\(choice.stop.id)|\(route.line.id)" : "\(choice.stop.id)|\(route.line.id)|\(route.destinationId)"
            }
        }
        .joined(separator: ",")
    }
}

// MARK: Rafraîchissement

/// Ce qui est à l'écran au moment de décider d'un appel.
struct TransitVisibility: Equatable, Sendable {
    /// L'app est au premier plan.
    var isAppActive: Bool
    /// La page qui porte l'affichage (Trajets, ou Accueil pour la carte) est la page courante.
    var isPageShown: Bool
    /// Un écran plein écran recouvre les pages : Bonne nuit, Invité, Réglages, cuisine.
    var hasCoveringScreen: Bool
    /// Écran noir d'absence.
    var isBlackout: Bool
    var isGoodNight: Bool
}

enum TransitPolicy {
    static let defaultRefreshSeconds = 45
    /// La carte d'accueil, affichée bien plus longtemps que la page, se contente de 2 minutes.
    static let homeInterval: TimeInterval = 120
    static let refreshRange = 30...60
    /// Les messages d'information changent peu : toutes les 5 minutes au plus.
    static let messagesInterval: TimeInterval = 300
    /// Plafond quotidien, bouton Tester et recherches compris. Tisséo ne publie pas de quota mais
    /// surveille l'usage par clé ; 45 s pendant 12 h d'affichage continu font moins de 1 000 appels.
    static let dailyRequestCap = 1500
    /// Après un échec : 1, 2, 4 puis 8 minutes au plus avant de réessayer.
    static let maxBackoff: TimeInterval = 480
    /// `expirationDate` ne retarde pas un appel de plus de 2 minutes.
    static let maxExpirationWait: TimeInterval = 120
    /// Passages plus vieux que ça : affichés comme anciens.
    static let staleAfter: TimeInterval = 180

    /// Seule la page affichée, au premier plan, sans écran par-dessus, rafraîchit.
    static func isVisible(_ visibility: TransitVisibility) -> Bool {
        visibility.isAppActive && visibility.isPageShown && !visibility.hasCoveringScreen
            && !visibility.isBlackout && !visibility.isGoodNight
    }

    static func backoff(failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return min(maxBackoff, 60 * pow(2, Double(min(failures, 10) - 1)))
    }
}

/// État des appels passés, pour décider du suivant.
struct TransitFetchState: Equatable, Sendable {
    var lastSchedules: Date?
    var schedulesExpireAt: Date?
    var lastMessages: Date?
    var consecutiveFailures = 0
    var lastFailure: Date?
}

struct TransitFetchPlan: Equatable, Sendable {
    var schedules: Bool
    var messages: Bool
    /// Prochain appel utile si rien n'est dû maintenant.
    var nextDue: Date

    var isEmpty: Bool { !schedules && !messages }
}

enum TransitFetchPlanner {
    /// Ce qu'il faut appeler maintenant. `force` (bouton Actualiser) ignore la cadence mais pas
    /// le retrait après échec de moins de 10 s ni le plafond quotidien, vérifié à part.
    static func plan(now: Date, state: TransitFetchState, refreshSeconds: Int, minimumInterval: TimeInterval? = nil,
                     force: Bool = false) -> TransitFetchPlan {
        let interval = max(TimeInterval(TransitSettingsRules.clampedRefresh(refreshSeconds)), minimumInterval ?? 0)
        if let failure = state.lastFailure, state.consecutiveFailures > 0 {
            let wait = force ? min(10, TransitPolicy.backoff(failures: state.consecutiveFailures))
                             : TransitPolicy.backoff(failures: state.consecutiveFailures)
            let retryAt = failure.addingTimeInterval(wait)
            if now < retryAt { return TransitFetchPlan(schedules: false, messages: false, nextDue: retryAt) }
        }
        var schedulesDue = now
        if !force, let last = state.lastSchedules {
            schedulesDue = last.addingTimeInterval(interval)
            if let expires = state.schedulesExpireAt {
                let capped = min(expires, last.addingTimeInterval(TransitPolicy.maxExpirationWait))
                schedulesDue = max(schedulesDue, capped)
            }
        }
        let messagesDue = state.lastMessages.map { $0.addingTimeInterval(TransitPolicy.messagesInterval) } ?? now
        let schedules = now >= schedulesDue
        let messages = now >= messagesDue
        let next = [schedules ? nil : schedulesDue, messages ? nil : messagesDue].compactMap { $0 }.min() ?? now
        return TransitFetchPlan(schedules: schedules, messages: messages, nextDue: next)
    }
}

/// Appels du jour, relus dans le stockage avant chaque appel, partagés entre instances.
struct TransitRequestLedger: Codable, Equatable, Sendable {
    var day: Date?
    var requests = 0
    /// Clé refusée par Tisséo : plus d'appel tant que la clé ne change pas.
    var refusedKeyFingerprint: String?

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = c.value(.day, default: nil)
        requests = c.value(.requests, default: 0)
        refusedKeyFingerprint = c.value(.refusedKeyFingerprint, default: nil)
    }

    /// Nouveau jour : compteur à zéro. Une horloge qui recule ne rend pas le budget.
    mutating func roll(today: Date) {
        if day.map({ today > $0 }) ?? true {
            day = today
            requests = 0
        }
    }

    var hasBudget: Bool { requests < TransitPolicy.dailyRequestCap }
}

// MARK: Réglages

enum TransitSettingsRules {
    static let maxStops = 2
    /// La recherche `places` refuse moins de 3 caractères.
    static let minimumSearchLength = 3

    static func clampedRefresh(_ seconds: Int) -> Int {
        min(TransitPolicy.refreshRange.upperBound, max(TransitPolicy.refreshRange.lowerBound, seconds))
    }

    /// Texte de recherche utilisable, ou nil s'il est trop court.
    static func searchTerm(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= minimumSearchLength ? trimmed : nil
    }

    static func canAddStop(_ stops: [TransitStopChoice]) -> Bool {
        stops.count < maxStops
    }

    /// Ajoute un arrêt s'il n'y est pas et s'il reste de la place. Un arrêt de démo n'est accepté
    /// qu'en mode Démo.
    static func adding(_ stop: TransitStop, to stops: [TransitStopChoice], allowsDemo: Bool = false) -> [TransitStopChoice] {
        let acceptable = isRealStop(stop) || (allowsDemo && stop.id.hasPrefix(DemoTransitData.idPrefix))
        guard acceptable, canAddStop(stops), !stops.contains(where: { $0.stop.id == stop.id }) else { return stops }
        return stops + [TransitStopChoice(stop: stop)]
    }

    /// Coche ou décoche un couple ligne et direction pour un arrêt.
    static func toggling(_ route: TransitRoute, at stopId: String, in stops: [TransitStopChoice]) -> [TransitStopChoice] {
        stops.map { choice in
            guard choice.stop.id == stopId else { return choice }
            var updated = choice
            if let index = updated.routes.firstIndex(where: { $0.id == route.id }) {
                updated.routes.remove(at: index)
            } else {
                updated.routes.append(route)
            }
            return updated
        }
    }

    /// Identifiant de zone d'arrêt Tisséo (`stop_area:SA_1033`). Les arrêts de démo n'en sont pas.
    static func isRealStop(_ stop: TransitStop) -> Bool {
        stop.id.hasPrefix("stop_area:") && !stop.id.hasPrefix(DemoTransitData.idPrefix)
    }

    /// Arrêts utilisables pour un appel réel.
    static func usableStops(_ stops: [TransitStopChoice]) -> [TransitStopChoice] {
        Array(stops.filter { isRealStop($0.stop) }.prefix(maxStops))
    }

    /// Clé saisie : espaces retirés, nil si vide ou si elle contient des espaces internes.
    static func normalizedKey(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8, !trimmed.contains(where: \.isWhitespace) else { return nil }
        return trimmed
    }
}
