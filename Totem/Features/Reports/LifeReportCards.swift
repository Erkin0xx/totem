import SwiftUI

/// Rapports, mails à traiter et sorties du week-end, sur la page Quotidien : rapport et mails côte à côte,
/// sorties sur toute la largeur.
struct LifeReportCards: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: theme.space.gutter) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: theme.space.gutter) {
                HouseReportCard()
                MailDigestCard()
            }
            OutingsCard()
        }
        .refreshesOutings(on: .life)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: theme.space.gutter, alignment: .top), count: 2)
    }
}

/// Le rapport bouge au jour près : un redessin par quart d'heure suffit.
private let reportSchedule = PeriodicTimelineSchedule(from: .now, by: 900)

/// Pastille de choix (Semaine, Mois, filtres des sorties).
struct ReportChip: View {
    @Environment(\.theme) private var theme
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(TotemFont.captionBold)
                .foregroundStyle(isSelected ? theme.colors.primaryText : theme.colors.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(isSelected ? theme.colors.primary : theme.colors.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: Rapport

private struct HouseReportCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var kind = ReportKind.week

    var body: some View {
        let reports = services.reports!
        TimelineView(reportSchedule) { context in
            let report = reports.report(kind, now: context.date)
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        SectionTitle("Rapport")
                        ForEach(ReportKind.allCases) { option in
                            ReportChip(label: option.label, isSelected: option == kind) { kind = option }
                        }
                    }
                    Text(ReportFormat.title(report.period, time: reports.time))
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                    if report.isEmpty {
                        Text(kind == .week
                             ? "Totem commence son journal : premier rapport lundi prochain."
                             : "Totem commence son journal : premier rapport le 1er du mois prochain.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    } else {
                        metrics(report)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(report.highlights.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(TotemFont.body)
                                    .foregroundStyle(theme.colors.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func metrics(_ report: HouseReport) -> some View {
        let totals = report.totals
        let format = FrenchFormat(time: services.environment.time)
        let tiles: [(String, String, String, String?)] = [
            ("bolt.fill", "Électricité", totals.energyKWh.map { "\(format.decimal($0, fractionDigits: 0)) kWh" } ?? "-",
             ReportFormat.change(report.energyChange)),
            ("house.fill", "À la maison", ReportFormat.hours(totals.presentHours), nil),
            ("figure.walk.departure", "Absence", ReportFormat.hours(totals.absentHours), nil),
            ("lightbulb.fill", "Lampes en absence", ReportFormat.duration(minutes: totals.lightsAwayMinutes), nil),
            ("fork.knife", "Recettes", "\(totals.recipes.count)", totals.timers > 0 ? "\(totals.timers) minuteur\(totals.timers > 1 ? "s" : "")" : nil),
            ("flame.fill", "Cheminée", "\(totals.fireplaceSessions)", nil),
        ]
        let columns = Array(repeating: GridItem(.flexible(), spacing: theme.space.grid, alignment: .topLeading), count: 3)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: theme.space.grid) {
            ForEach(tiles, id: \.1) { icon, label, value, detail in
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                    Text(value)
                        .font(theme.typography.title.monospacedDigit())
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(detail.map { "\(label), \($0)" } ?? label)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(theme.space.grid)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.colors.surface2, in: .rect(cornerRadius: theme.shape.controlRadius))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Mails

private struct MailDigestCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var error: String?

    var body: some View {
        // Mode Invité : les mails ne s'affichent jamais.
        if !services.modes.isActive(.guest) {
            content
        }
    }

    private var content: some View {
        let service = services.supabase.reports
        let time = services.environment.time
        let pending = MailDigestRules.pending(service.mailDigests)
        return TimelineView(reportSchedule) { context in
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Mails à traiter") {
                        DemoBadgeIfNeeded(mode: service.mode)
                        if !pending.isEmpty {
                            Text("\(pending.count)")
                                .font(TotemFont.captionBold)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                    if pending.isEmpty {
                        Text(emptyText(service))
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    } else {
                        ForEach(pending.prefix(MailDigestRules.maxShown)) { digest in
                            row(digest, now: context.date, time: time)
                        }
                        if pending.count > MailDigestRules.maxShown {
                            Text("Et \(pending.count - MailDigestRules.maxShown) de plus")
                                .font(TotemFont.caption)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                    if let error {
                        Text(error)
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.warning)
                    }
                }
            }
        }
    }

    private func emptyText(_ service: any ReportsSupabaseService) -> String {
        if let message = service.health.message, service.mode == .live { return message }
        return "Rien à traiter. Claude dépose ici les mails qui demandent une action."
    }

    private func row(_ digest: MailDigest, now: Date, time: TimeContext) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(MailDigestRules.senderName(digest.sender))
                        .font(TotemFont.captionBold)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                    if let due = digest.dueOn {
                        let urgent = MailDigestRules.isUrgent(due, now: now, time: time)
                        Text(MailDigestRules.dueLabel(due, now: now, time: time))
                            .font(TotemFont.badge)
                            .foregroundStyle(urgent ? theme.colors.primaryText : theme.colors.textMuted)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(urgent ? theme.colors.warning : theme.colors.surface2, in: Capsule())
                    }
                }
                Text(digest.subject.nonEmptyTrimmed ?? "Sans objet")
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                if let action = digest.action {
                    Label(action, systemImage: "arrow.turn.down.right")
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                }
                if !digest.summary.isEmpty {
                    Text(digest.summary)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                statusButton(digest, .done, icon: "checkmark", label: "Marquer comme fait")
                statusButton(digest, .ignored, icon: "xmark", label: "Ignorer")
            }
        }
        .padding(.vertical, 4)
    }

    private func statusButton(_ digest: MailDigest, _ status: MailDigestStatus, icon: String, label: String) -> some View {
        Button {
            Task {
                do {
                    try await services.supabase.reports.setStatus(digest.id, status)
                    error = nil
                } catch {
                    self.error = (error as? LocalizedError)?.errorDescription ?? "Statut non enregistré."
                }
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(status == .done ? theme.colors.text : theme.colors.textMuted)
                .frame(width: 44, height: 44)
                .background(theme.colors.surface2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) : \(digest.subject)")
    }
}

// MARK: Sorties

private struct OutingsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var filter = OutingFilter.all
    private static let limit = 6

    var body: some View {
        let service = services.outings
        let time = services.environment.time
        TimelineView(reportSchedule) { context in
            let now = context.date
            let window = service.window ?? OutingRules.window(now: now, time: time)
            let picks = OutingRules.picks(service.events, window: window, now: now, filter: filter, limit: Self.limit, time: time)
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Sorties du week-end") {
                        DemoBadgeIfNeeded(mode: service.mode)
                        Text(OutingFormat.window(window, time: time))
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(OutingFilter.allCases) { option in
                                ReportChip(label: option.label, isSelected: option == filter) { filter = option }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    if picks.isEmpty {
                        emptyState(service.status, hasEvents: !service.events.isEmpty)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top),
                                            GridItem(.flexible(), spacing: 16, alignment: .top)],
                                  alignment: .leading, spacing: 10) {
                            ForEach(picks) { pick in
                                OutingRow(pick: pick, now: now, time: time)
                            }
                        }
                    }
                    footer(service.status, updatedAt: service.updatedAt)
                }
            }
        }
    }

    @ViewBuilder
    private func emptyState(_ status: FetchStatus, hasEvents: Bool) -> some View {
        switch status {
        case .idle, .loading:
            Skeleton(height: 60)
        case .failed(let message):
            Text("Agenda indisponible. \(message)")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
        case .loaded, .stale:
            Text(hasEvents && filter != .all ? "Rien dans cette catégorie ce week-end." : "Aucune sortie publiée pour ce week-end.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
    }

    private func footer(_ status: FetchStatus, updatedAt: Date?) -> some View {
        var text = OutingFormat.attribution(updatedAt: updatedAt, time: services.environment.time)
        if case .stale(let message) = status { text += ". \(message)" }
        return Text(text)
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textMuted)
            .lineLimit(1)
    }
}

/// Ligne d'une sortie : icône de catégorie, titre, lieu, moment et prix.
struct OutingRow: View {
    @Environment(\.theme) private var theme
    let pick: OutingPick
    let now: Date
    let time: TimeContext
    var compact = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: pick.category.systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(theme.colors.text)
                .frame(width: 36, height: 36)
                .background(theme.colors.surface2, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(pick.event.title)
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(compact ? 1 : 2)
                HStack(spacing: 6) {
                    Text(OutingFormat.when(pick, now: now, time: time))
                        .font(TotemFont.captionBold)
                        .foregroundStyle(theme.colors.text)
                    if let place = pick.event.place {
                        Text(place)
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(1)
                    }
                }
                if !compact, let price = OutingFormat.price(pick) {
                    Text(price)
                        .font(TotemFont.badge)
                        .foregroundStyle(pick.isFree == true ? theme.colors.text : theme.colors.textMuted)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: compact ? 40 : 56, alignment: .top)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Lecture

extension View {
    /// Relit l'agenda des sorties quand `page` est regardée (arrivée sur la page, ouverture de l'app).
    func refreshesOutings(on page: Page) -> some View {
        modifier(OutingsRefresher(page: page))
    }
}

private struct OutingsRefresher: ViewModifier {
    @Environment(AppServices.self) private var services
    let page: Page

    func body(content: Content) -> some View {
        // La clé du jour relance la lecture après minuit : l'iPad mural ne quitte jamais la page.
        TimelineView(.periodic(from: .now, by: 900)) { context in
            content
                .task(id: HouseLogRules.dayKey(context.date, time: services.environment.time)) { await refresh() }
        }
        // Les pages du défilement restent chargées : `task` ne revient pas à chaque arrivée.
        .onChange(of: services.router.page) { _, current in
            if current == page { Task { await refresh() } }
        }
        .onChange(of: services.router.screen) { _, screen in
            if screen == nil { Task { await refresh() } }
        }
    }

    private func refresh() async {
        let router = services.router
        guard OutingRules.isWatched(page: router.page, target: page, hasScreen: router.screen != nil,
                                    isBlackout: router.isBlackout, isGoodNight: services.modes.isActive(.goodNight),
                                    isAbsent: services.supabase.presence.state == .absent) else { return }
        await services.outings.refreshIfNeeded()
    }
}
