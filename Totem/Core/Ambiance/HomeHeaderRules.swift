import Foundation

/// Pastille contextuelle de l'en-tête : une phrase courte sur ce qui compte maintenant (décision 029).
enum HomeContextPill: Hashable, Sendable {
    /// Veille au soir du ramassage : « Bac jaune à sortir ».
    case bins(BinReminder)
    /// Rendez-vous qui commence dans moins d'une heure.
    case soon(title: String, start: Date)
    /// Le soir : le réveil du matin qui vient.
    case wake(WallClock)
    /// Le soir, sans réveil : le premier rendez-vous du matin qui vient.
    case morning(title: String, start: Date)
}

/// Pastilles de l'en-tête, dans l'ordre d'affichage.
enum HomeHeaderPill: Hashable, Sendable {
    case weather
    case rain(RainOutlook)
    case context(HomeContextPill)
    /// Cartes repliées par le gabarit : « 3 de plus ».
    case folded(Int)
}

/// En-tête de l'accueil : horloge, date et au plus quatre pastilles (spécification, densité). Météo toujours,
/// pluie si elle arrive dans l'heure, une pastille contextuelle, « N de plus » s'il y a des cartes repliées.
/// Quatre au plus par construction : la pastille des cartes repliées ne peut pas être écartée, elle est leur seule
/// entrée. L'air et le pollen ont quitté l'accueil (décision 029) : ils restent sur la page Météo.
enum HomeHeaderRules {
    static let maxPills = 4
    /// Un rendez-vous qui commence dans moins de ce délai passe dans la pastille.
    static let soonWindow: TimeInterval = 60 * 60
    /// Le rendez-vous du lendemain compte s'il commence avant midi.
    static let morningEnd = WallClock(hour: 12, minute: 0)

    static func pills(rain: RainOutlook?, context: HomeContextPill?, foldedCount: Int) -> [HomeHeaderPill] {
        var pills: [HomeHeaderPill] = [.weather]
        if let rain { pills.append(.rain(rain)) }
        if let context { pills.append(.context(context)) }
        if foldedCount > 0 { pills.append(.folded(foldedCount)) }
        return pills
    }

    /// « 1 de plus », « 3 de plus » : le nombre seul (« +3 ») ne disait pas de quoi.
    static func foldedText(_ count: Int) -> String {
        "\(count) de plus"
    }

    /// Ce que la pastille contextuelle montre : la première règle qui s'applique.
    /// 1. Les poubelles à sortir, la veille au soir du ramassage (pas le matin même) ;
    /// 2. le prochain rendez-vous à heure fixe s'il commence dans moins d'une heure ;
    /// 3. le soir (`isEvening`), l'heure qui compte le matin qui vient : son réveil, sinon son premier rendez-vous
    ///    avant midi ; rien si ce jour est un jour de repos (RTT, congé, férié).
    ///
    /// `wakeShownElsewhere` : le réveil est déjà affiché ailleurs sur l'écran (pastille d'action « Réveil ») ; la
    /// règle 3 passe alors directement au rendez-vous, pour ne pas écrire deux fois la même heure.
    static func context(now: Date, bins: BinReminder?, events: [CalendarEvent], isEvening: Bool,
                        wake: WallClock?, morningIsOff: Bool, wakeShownElsewhere: Bool,
                        time: TimeContext) -> HomeContextPill? {
        if let bins, !bins.isCollectionToday { return .bins(bins) }
        let timed = events.filter { !$0.isAllDay }.sorted(by: AgendaRules.precedes)
        if let next = timed.first(where: { $0.start > now && $0.start.timeIntervalSince(now) < soonWindow }) {
            return .soon(title: next.title, start: next.start)
        }
        guard isEvening else { return nil }
        // Jour sans réveil (RTT, congé, férié) : seule l'heure du réveil se tait, le premier rendez-vous du matin
        // reste utile (le dentiste un jour de RTT).
        if let wake, !wakeShownElsewhere, !morningIsOff { return .wake(wake) }
        let day = WakeAlarmRules.targetDay(now: now, time: time)
        let noon = time.date(on: day, at: morningEnd)
        guard let first = timed.first(where: { $0.start >= day && $0.start < noon && $0.start > now }) else {
            return nil
        }
        return .morning(title: first.title, start: first.start)
    }

    /// Texte de l'action rapide Réveil : « Demain 7:15 » quand le réveil visé est celui de demain, l'heure seule
    /// avant 4 h (c'est le réveil de ce matin). Les autres réveils du même matin sont lus par VoiceOver et dans
    /// l'écran Réveils, pas comptés ici.
    static func wakeText(first: WallClock?, isLoaded: Bool, now: Date, time: TimeContext) -> String {
        guard isLoaded else { return "Réveil" }
        guard let first else { return "Aucun réveil" }
        let clock = WakeAlarmRules.timeText(first)
        let target = WakeAlarmRules.targetDay(now: now, time: time)
        return time.isSameDay(target, now) ? clock : "Demain \(clock)"
    }

    /// Le soir au sens de la pastille : soirée et nuit du moment affiché ; sans moment (adaptation coupée), à
    /// partir de 18 h ou avant 4 h.
    static func isEvening(period: DayPeriod?, now: Date, time: TimeContext) -> Bool {
        if let period { return period == .evening || period == .night }
        let minutes = time.wallClock(of: now).minutesSinceMidnight
        return minutes >= 18 * 60 || minutes < WakeAlarmRules.cutoffHour * 60
    }
}
