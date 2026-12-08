import SwiftUI

/// Cartes de la vie administrative pour la page Quotidien, dans leur propre grille de deux colonnes.
/// Le conteneur porte la feuille d'édition et la relecture des vacances : une grille paresseuse peut ne pas
/// instancier une carte hors de l'écran.
struct LifeAdminCards: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var editing: AdminEditorKind?

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: theme.space.column) {
            SubscriptionsCard { editing = .subscriptions }
            DeadlinesCard { editing = .deadlines }
            SavingsCard { editing = .goals }
            SchoolHolidaysCard()
        }
        .sheet(item: $editing) { kind in AdminEditorSheet(kind: kind) }
        .task { await refreshHolidays() }
        // Les pages du défilement restent chargées : `task` ne revient pas à chaque arrivée.
        .onChange(of: services.router.page) { _, page in
            if page == .life { Task { await refreshHolidays() } }
        }
        // Bonne nuit, Invité : la feuille se ferme pour laisser passer l'écran dédié.
        .onChange(of: services.router.screen) { _, screen in
            if screen != nil { editing = nil }
        }
        .onHomeReturnOrCover { editing = nil }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: theme.space.column, alignment: .top), count: 2)
    }

    private func refreshHolidays() async {
        let router = services.router
        guard SchoolHolidayFetchPolicy.isWatched(page: router.page, hasScreen: router.screen != nil,
                                                 isBlackout: router.isBlackout,
                                                 isGoodNight: services.modes.isActive(.goodNight),
                                                 isAbsent: services.supabase.presence.state == .absent) else { return }
        await services.schoolHolidays.refreshIfNeeded(zone: services.settings.value.admin.schoolZone)
    }
}

/// Éditeur ouvert en feuille depuis une carte.
enum AdminEditorKind: String, Identifiable {
    case subscriptions, deadlines, goals

    var id: String { rawValue }
}

/// Les cartes se jouent au jour près : un redessin par quart d'heure suffit.
private let adminSchedule = PeriodicTimelineSchedule(from: .now, by: 900)

private struct AdminCardHeader: View {
    @Environment(\.theme) private var theme
    let title: String
    var editLabel: String
    var edit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            SectionTitle(title)
            Button(action: edit) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: 40, height: 40)
                    .background(theme.colors.surface2, in: Circle())
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(editLabel)
            // Zone tactile de 60 pt qui déborde sur la marge de la carte sans grandir l'en-tête.
            .padding(.vertical, -10)
            .padding(.trailing, -10)
        }
    }
}

private struct EmptyLine: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(TotemFont.body)
            .foregroundStyle(theme.colors.textMuted)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

// MARK: Abonnements

private struct SubscriptionsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let edit: () -> Void
    private static let maxRows = 4

    var body: some View {
        let time = services.environment.time
        let subscriptions = services.admin.data.subscriptions
        TimelineView(adminSchedule) { context in
            let now = context.date
            let text = AdminFormat(time: time)
            let monthly = SubscriptionRules.monthlyTotal(subscriptions)
            let active = subscriptions.filter(\.isActive).count
            let upcoming = SubscriptionRules.upcoming(subscriptions, now: now, time: time)
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    AdminCardHeader(title: "Abonnements", editLabel: "Modifier les abonnements") { edit() }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(text.format.euros(monthly, alwaysCents: true))
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.colors.text)
                        Text("par mois")
                            .font(TotemFont.bodyBold)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    .accessibilityElement(children: .combine)
                    Text("\(text.format.euros(monthly * 12)) par an, \(active) \(active > 1 ? "actifs" : "actif")")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                    CardLabel("Le mois qui vient")
                        .padding(.top, 4)
                    if upcoming.isEmpty {
                        EmptyLine(text: subscriptions.isEmpty ? "Aucun abonnement saisi." : "Aucune échéance dans les 30 jours.")
                    } else {
                        ForEach(upcoming.prefix(Self.maxRows)) { due in
                            row(due, now: now, text: text)
                        }
                        if upcoming.count > Self.maxRows {
                            Text("Et \(upcoming.count - Self.maxRows) de plus, \(text.format.euros(upcoming.dropFirst(Self.maxRows).reduce(0) { $0 + $1.subscription.amount }))")
                                .font(TotemFont.caption)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                }
            }
        }
    }

    private func row(_ due: SubscriptionDue, now: Date, text: AdminFormat) -> some View {
        let days = services.environment.time.daysBetween(now, due.date)
        return HStack(spacing: 12) {
            Image(systemName: due.subscription.category.systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 24)
            Text(due.subscription.name)
                .font(TotemFont.eventTitle)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(days <= 1 ? text.countdown(days) : text.format.relativeDay(due.date, now: now, short: true))
                .font(TotemFont.status)
                .foregroundStyle(days <= 1 ? theme.colors.warning : theme.colors.textMuted)
            Text(text.format.euros(due.subscription.amount, alwaysCents: true))
                .font(TotemFont.bodyBold.monospacedDigit())
                .foregroundStyle(theme.colors.text)
                .frame(minWidth: 76, alignment: .trailing)
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Échéances

private struct DeadlinesCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let edit: () -> Void
    private static let maxRows = 5

    var body: some View {
        let time = services.environment.time
        let deadlines = services.admin.data.deadlines
        TimelineView(adminSchedule) { context in
            let now = context.date
            let text = AdminFormat(time: time)
            let upcoming = DeadlineRules.upcoming(deadlines, now: now, time: time)
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    AdminCardHeader(title: "À venir", editLabel: "Modifier les échéances", edit: edit)
                    if upcoming.isEmpty {
                        EmptyLine(text: deadlines.isEmpty
                                  ? "Aucune échéance saisie : assurance, contrôle technique, impôts, passeport..."
                                  : "Aucune échéance à venir.")
                    } else {
                        ForEach(upcoming.prefix(Self.maxRows)) { due in
                            row(due, now: now, text: text)
                        }
                    }
                }
            }
        }
    }

    private func row(_ due: DeadlineDue, now: Date, text: AdminFormat) -> some View {
        let urgent = due.isWithinReminder
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(due.deadline.title.nonEmptyTrimmed ?? "Échéance")
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                Text(text.day(due.date, now: now) + (due.deadline.recursYearly ? ", chaque année" : ""))
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(text.countdown(due.daysLeft))
                .font(TotemFont.captionBold)
                .foregroundStyle(urgent ? theme.colors.primaryText : theme.colors.textMuted)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(urgent ? theme.colors.warning : theme.colors.surface2, in: Capsule())
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Épargne

private struct SavingsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let edit: () -> Void
    private static let maxGoals = 3

    var body: some View {
        let time = services.environment.time
        let goals = services.admin.data.goals
        TimelineView(adminSchedule) { context in
            let now = context.date
            let text = AdminFormat(time: time)
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    AdminCardHeader(title: "Épargne", editLabel: "Modifier les objectifs d'épargne", edit: edit)
                    if goals.isEmpty {
                        EmptyLine(text: "Aucun objectif : un voyage, un achat, une réserve.")
                    } else {
                        ForEach(goals.prefix(Self.maxGoals)) { goal in
                            goalView(goal, progress: SavingsRules.progress(goal, now: now, time: time), now: now, text: text)
                        }
                    }
                }
            }
        }
    }

    private func goalView(_ goal: SavingsGoal, progress: SavingsProgress, now: Date, text: AdminFormat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(goal.name.nonEmptyTrimmed ?? "Objectif")
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(text.format.percent(progress.fraction * 100))
                    .font(TotemFont.bodyBold.monospacedDigit())
                    .foregroundStyle(progress.state == .reached ? theme.colors.positive : theme.colors.text)
            }
            ProgressCapsule(fraction: progress.fraction)
            HStack {
                Text("\(text.format.euros(goal.current)) sur \(text.format.euros(goal.target))")
                Spacer(minLength: 8)
                Text(text.savingsLine(progress, goal: goal, now: now))
                    .foregroundStyle(progress.state == .overdue ? theme.colors.warning : theme.colors.textMuted)
            }
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Vacances scolaires

private struct SchoolHolidaysCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let time = services.environment.time
        let service = services.schoolHolidays
        let zone = services.settings.value.admin.schoolZone
        TimelineView(adminSchedule) { context in
            let now = context.date
            let text = AdminFormat(time: time)
            let status = SchoolHolidayRules.status(service.holidays, zone: zone, now: now, time: time)
            let following = SchoolHolidayRules.following(service.holidays, zone: zone, now: now, limit: 2, time: time)
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Vacances scolaires") {
                        DemoBadgeIfNeeded(mode: service.mode)
                        Text(zone)
                            .font(TotemFont.captionBold)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    headline(status, serviceStatus: service.status, text: text)
                    if !following.isEmpty {
                        CardLabel("Ensuite")
                            .padding(.top, 4)
                        ForEach(following) { holiday in
                            HStack(alignment: .firstTextBaseline) {
                                Text(holiday.name)
                                    .font(TotemFont.eventTitle)
                                    .foregroundStyle(theme.colors.text)
                                Spacer(minLength: 8)
                                Text(text.day(holiday.start, now: now))
                                    .font(TotemFont.status)
                                    .foregroundStyle(theme.colors.textMuted)
                            }
                            .lineLimit(1)
                            .frame(minHeight: 28)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func headline(_ status: SchoolHolidayStatus, serviceStatus: FetchStatus, text: AdminFormat) -> some View {
        switch status {
        case .inProgress(let holiday, let days):
            big(caption: "En cours", title: holiday.name,
                detail: days.map { "\(text.holidayReturn(holiday)), \(text.countdown($0).lowercased())" } ?? text.holidayRange(holiday))
        case .upcoming(let holiday, let days):
            big(caption: text.countdown(days), title: holiday.name, detail: text.holidayRange(holiday))
        case .none:
            switch serviceStatus {
            case .loading, .idle:
                Skeleton(height: 72)
            case .failed(let message), .stale(let message):
                EmptyLine(text: "Calendrier scolaire indisponible. \(message)")
            case .loaded:
                EmptyLine(text: "Aucune période publiée pour cette zone.")
            }
        }
    }

    private func big(caption: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(theme.colors.text)
            Text(title)
                .font(TotemFont.tileName)
                .foregroundStyle(theme.colors.text)
            Text(detail)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}
