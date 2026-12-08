import SwiftUI

/// Cartes du lot Travail sur la page Quotidien : congés, ponts à poser, état des sites.
/// Trois cellules de la grille ; l'agenda n'est relu qu'à l'affichage de la page et après une pose.
struct LifeWorkCards: View {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    @State private var overview: WorkOverview?
    @State private var version = 0

    private struct ReloadKey: Equatable {
        var isShown: Bool
        var version: Int
        var calendarMode: ServiceMode
        var authorization: CalendarAuthorization
        var partnerCalendarId: String?
        var periods: [LeavePeriodKind]
    }

    var body: some View {
        LeaveBalanceCard(overview: overview)
            .task(id: reloadKey) {
                guard reloadKey.isShown else { return }
                await load()
            }
        BridgesCard(overview: overview) { version += 1 }
        SitesStatusCard()
    }

    private var reloadKey: ReloadKey {
        let router = services.router
        let settings = services.settings.value
        return ReloadKey(
            isShown: scenePhase == .active && router.page == .life && router.screen == nil
                && !services.modes.isActive(.goodNight),
            version: version,
            calendarMode: services.calendar.mode,
            authorization: services.calendar.authorization,
            partnerCalendarId: settings.calendar.partnerCalendarId,
            periods: LeaveKind.allCases.map { settings.work.allowance($0).period }
        )
    }

    private func load() async {
        let calendar = services.calendar
        let time = services.environment.time
        let now = services.environment.clock.now
        let settings = services.settings.value
        let window = WorkOverviewRules.window(now: now, settings: settings.work, time: time)
        let readable = calendar.authorization == .fullAccess
        let events = readable ? await calendar.events(in: window) : []
        var holidays: [Holiday] = []
        for year in LeaveRules.years(of: window, time: time) {
            holidays += await services.holidays.holidays(year: year)
        }
        guard !Task.isCancelled else { return }
        let partnerId = calendar.mode == .demo
            ? DemoCalendarService.effectivePartner(settings.calendar.partnerCalendarId)
            : settings.calendar.partnerCalendarId
        let partnerName = partnerId.flatMap { id in calendar.calendars.first { $0.id == id }?.title }
        overview = WorkOverviewRules.make(events: events, holidays: holidays, window: window,
                                          hasPartnerCalendar: readable && partnerId != nil, partnerName: partnerName,
                                          calendarReadable: readable, now: now, time: time)
    }
}

// MARK: Congés

private struct LeaveBalanceCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let overview: WorkOverview?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CardLabel("Congés")
                    Spacer()
                    DemoBadgeIfNeeded(mode: services.calendar.mode)
                }
                if let overview {
                    if !overview.calendarReadable {
                        Text("Agenda non relié : les RTT et CP posés ne se voient pas.")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(LeaveKind.allCases) { kind in
                        if kind != LeaveKind.allCases.first { Divider().overlay(theme.colors.border) }
                        row(kind, overview: overview)
                    }
                } else {
                    Skeleton(height: 70)
                    Skeleton(height: 70)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ kind: LeaveKind, overview: WorkOverview) -> some View {
        let time = services.environment.time
        let now = services.environment.clock.now
        if let balance = WorkOverviewRules.balance(kind, overview: overview, settings: services.settings.value.work,
                                                   isDemo: services.calendar.mode == .demo, now: now, time: time) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(kind.title)
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                    Spacer()
                    Text(LeaveRules.periodText(balance, time: time))
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                }
                let parts = LeaveRules.remainingParts(balance)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(parts.value)
                        .font(TotemFont.pillValue)
                        .foregroundStyle(balance.remaining < 0 ? theme.colors.danger : theme.colors.text)
                    Text(parts.rest)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
                ProgressCapsule(fraction: balance.total > 0 ? balance.remaining / balance.total : 0)
                Text(LeaveRules.upcomingText(balance) ?? "Aucun posé à venir")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([LeaveRules.summary(balance), LeaveRules.upcomingText(balance)]
                .compactMap { $0 }.joined(separator: ", "))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(kind.title)
                    .font(TotemFont.tileName)
                    .foregroundStyle(theme.colors.text)
                Text("Droits à saisir dans Réglages, Travail.")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
            .frame(minHeight: theme.space.minTouch, alignment: .leading)
        }
    }
}

// MARK: Ponts

private struct BridgesCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let overview: WorkOverview?
    let onPosed: () -> Void
    @State private var pending: Bridge?
    @State private var isPosing = false
    @State private var feedback: String?

    var body: some View {
        let time = services.environment.time
        let format = FrenchFormat(time: time)
        let now = services.environment.clock.now
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    CardLabel("Ponts à poser")
                    Spacer()
                    DemoBadgeIfNeeded(mode: services.calendar.mode)
                }
                if let overview {
                    let rtt = WorkOverviewRules.balance(.rtt, overview: overview, settings: services.settings.value.work,
                                                        isDemo: services.calendar.mode == .demo, now: now, time: time)
                    let bridges = WorkOverviewRules.bridges(overview: overview, rtt: rtt, now: now, time: time)
                    if bridges.isEmpty {
                        Text(rtt.map { $0.freeToPlan < 1 } == true
                             ? "Plus de RTT à poser sur la période."
                             : "Aucun pont rentable dans les 12 prochains mois.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .frame(minHeight: theme.space.minTouch, alignment: .leading)
                    }
                    ForEach(bridges) { bridge in
                        row(bridge, partnerName: overview.partnerName, format: format,
                            canPose: overview.calendarReadable)
                    }
                    if let feedback {
                        Text(feedback)
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    } else if bridges.contains(where: { $0.partnerFree == true }), bridges.contains(where: { $0.partnerFree == false }) {
                        Text("En tête : les jours où \(overview.partnerName ?? "ta copine") est libre aussi.")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                } else {
                    Skeleton(height: 56)
                    Skeleton(height: 56)
                    Skeleton(height: 56)
                }
            }
        }
        .confirmationDialog(pending.map { BridgeRules.confirmationText($0, format: format) } ?? "",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { bridge in
            Button("Poser \(bridge.cost) RTT") {
                Task { await pose(bridge) }
            }
            Button("Annuler", role: .cancel) {}
        } message: { bridge in
            Text("\(BridgeRules.gainText(bridge)). Le statut RTT est créé dans le calendrier Totem.")
        }
    }

    private func row(_ bridge: Bridge, partnerName: String?, format: FrenchFormat, canPose: Bool) -> some View {
        Button {
            feedback = nil
            pending = bridge
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(BridgeRules.daysText(bridge, format: format))
                        .font(TotemFont.eventTitle)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if bridge.partnerFree == true {
                        Text("\(partnerName ?? "À deux") libre")
                            .font(TotemFont.badge)
                            .foregroundStyle(theme.colors.positive)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .overlay(Capsule().strokeBorder(theme.colors.positive.opacity(0.5), lineWidth: 1))
                    }
                }
                Text("\(BridgeRules.holidaysText(bridge)) · \(BridgeRules.gainText(bridge))")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(theme.colors.surface2, in: .rect(cornerRadius: theme.shape.controlRadius))
            .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
        }
        .buttonStyle(.plain)
        .disabled(!canPose || isPosing)
        .accessibilityLabel("\(BridgeRules.daysText(bridge, format: format)), \(BridgeRules.holidaysText(bridge)), \(BridgeRules.gainText(bridge))")
        .accessibilityHint("Poser les RTT")
    }

    private func pose(_ bridge: Bridge) async {
        isPosing = true
        defer { isPosing = false }
        let time = services.environment.time
        do {
            for run in bridge.runs(time: time) {
                try await services.calendar.setStatus(.rtt, days: run)
            }
            feedback = "\(bridge.cost) RTT \(bridge.cost > 1 ? "posés" : "posé") dans l'agenda."
            onPosed()
        } catch {
            feedback = error.localizedDescription
        }
    }
}

// MARK: Sites

private struct SitesStatusCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let sites = services.sites
        let time = services.environment.time
        let format = FrenchFormat(time: time)
        let now = services.environment.clock.now
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    CardLabel("État des sites")
                    DemoBadgeIfNeeded(mode: sites.mode)
                    Spacer()
                    if !sites.statuses.isEmpty {
                        Button {
                            Task { await services.sites.checkNow() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(theme.colors.textMuted)
                                .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(sites.isChecking)
                        .accessibilityLabel("Vérifier les sites maintenant")
                    }
                }
                .frame(height: 28)
                if sites.statuses.isEmpty {
                    Text("Ajouter des sites dans Réglages, Travail.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                    Button("Ouvrir les Réglages") { services.router.present(.settings) }
                        .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                } else {
                    ForEach(sites.statuses) { status in
                        SiteRow(status: status, format: format, now: now)
                    }
                    if sites.isChecking {
                        Text("Vérification en cours")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    } else if let last = sites.lastRun {
                        Text("Vérifié à \(format.clock(last))")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }
        }
    }
}

private struct SiteRow: View {
    @Environment(\.theme) private var theme
    let status: SiteStatus
    let format: FrenchFormat
    let now: Date

    var body: some View {
        let expiry = SiteRules.expiryText(status, now: now, time: format.time)
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 12, height: 12)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.site.label)
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(SiteRules.stateText(status, format: format))
                    .font(TotemFont.status)
                    .foregroundStyle(status.light == .down ? theme.colors.danger : theme.colors.textMuted)
                    .lineLimit(1)
                if let expiry {
                    Text(expiry.text)
                        .font(TotemFont.caption)
                        .foregroundStyle(expiry.isWarning ? theme.colors.warning : theme.colors.textMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: theme.space.minTouch, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch status.light {
        case .unknown: theme.colors.textMuted
        case .up: theme.colors.positive
        case .suspect: theme.colors.warning
        case .down: theme.colors.danger
        }
    }
}
