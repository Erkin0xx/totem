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
            partnerCalendarId: settings.calendar.partnerCalendarId
        )
    }

    private func load() async {
        let calendar = services.calendar
        let time = services.environment.time
        let now = services.environment.clock.now
        let settings = services.settings.value
        let window = WorkOverviewRules.window(now: now, time: time)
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

// MARK: Compteurs

private struct LeaveBalanceCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let overview: WorkOverview?

    var body: some View {
        let time = services.environment.time
        let now = services.environment.clock.now
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                SectionTitle(title: "Jours") {
                    Text(LeaveRules.yearText(LeaveRules.trackedYear(now: now, time: time), time: time))
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize()
                    DemoBadgeIfNeeded(mode: services.calendar.mode)
                }
                if let overview {
                    if !overview.calendarReadable {
                        Text("Agenda non relié : les statuts posés ne se voient pas.")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(DayStatusKind.allCases, id: \.self) { kind in
                        if kind != DayStatusKind.allCases.first { Divider().overlay(theme.colors.border) }
                        row(WorkOverviewRules.counter(kind, overview: overview, settings: services.settings.value.work,
                                                      isDemo: services.calendar.mode == .demo, now: now, time: time))
                    }
                } else {
                    ForEach(0..<4, id: \.self) { _ in Skeleton(height: 44) }
                }
            }
        }
    }

    private func row(_ counter: StatusCounter) -> some View {
        let parts = LeaveRules.valueParts(counter)
        let isOver = (counter.remaining ?? 0) < 0 || (!counter.kind.isLeave && counter.total.map { counter.taken > $0 } == true)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(counter.kind.title)
                    .font(TotemFont.tileName)
                    .foregroundStyle(theme.colors.text)
                    .frame(width: 76, alignment: .leading)
                Text(parts.value)
                    .font(TotemFont.pillValue)
                    .monospacedDigit()
                    .foregroundStyle(isOver ? theme.colors.danger : theme.colors.text)
                Text(parts.rest)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            if let total = counter.total, total > 0 {
                let used = counter.kind.isLeave ? (counter.remaining ?? 0) : counter.taken
                ProgressCapsule(fraction: min(1, max(0, used / total)))
            }
            Text(LeaveRules.upcomingText(counter))
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(LeaveRules.summary(counter)), \(LeaveRules.upcomingText(counter))")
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
            VStack(alignment: .leading, spacing: theme.space.grid) {
                SectionTitle(title: "Ponts à poser") {
                    DemoBadgeIfNeeded(mode: services.calendar.mode)
                }
                if let overview {
                    let budgets = WorkOverviewRules.budgets(overview: overview, settings: services.settings.value.work,
                                                            isDemo: services.calendar.mode == .demo, now: now, time: time)
                    let bridges = WorkOverviewRules.bridges(overview: overview, settings: services.settings.value.work,
                                                            isDemo: services.calendar.mode == .demo, now: now, time: time)
                    if bridges.isEmpty {
                        Text(!budgets.isEmpty && budgets.allSatisfy { $0.days < 1 }
                             ? "Plus de RTT à poser cette année ni la suivante."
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
                    } else if bridges.contains(where: { $0.partnerFree == true }) {
                        let partner = overview.partnerName ?? "ta copine"
                        Text(bridges.contains(where: { $0.partnerFree == false })
                             ? "En tête, avec son nom : les jours où \(partner) est libre aussi."
                             : "\(overview.partnerName ?? "Ta copine") est libre aussi ces jours-là.")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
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
        .onHomeReturnOrCover { pending = nil }
    }

    private func row(_ bridge: Bridge, partnerName: String?, format: FrenchFormat, canPose: Bool) -> some View {
        Button {
            feedback = nil
            pending = bridge
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                let days = Text(BridgeRules.daysText(bridge, format: format))
                    .font(TotemFont.eventTitle)
                    .foregroundStyle(theme.colors.text)
                    .multilineTextAlignment(.leading)
                // La pastille passe sous les jours plutôt que de couper « Du 28 au 31 décembre » en deux lignes.
                if bridge.partnerFree == true {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: theme.space.iconGap) {
                            days.lineLimit(1).fixedSize()
                            Spacer(minLength: 4)
                            partnerBadge(partnerName)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            days.lineLimit(2)
                            partnerBadge(partnerName)
                        }
                    }
                } else {
                    days.lineLimit(2)
                }
                Text("\(BridgeRules.holidaysText(bridge)) · \(BridgeRules.gainText(bridge))")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, theme.space.grid)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        }
        .buttonStyle(TileButtonStyle())
        .disabled(!canPose || isPosing)
        .accessibilityLabel("\(BridgeRules.daysText(bridge, format: format)), \(BridgeRules.holidaysText(bridge)), \(BridgeRules.gainText(bridge))")
        .accessibilityHint("Poser les RTT")
    }

    /// Pastille blanche au nom de la personne libre aussi (« Léa ») ; la légende sous la liste dit ce qu'elle
    /// veut dire, VoiceOver la lit en entier. Pas de vert : la page garde l'orange et le rouge pour les alertes.
    private func partnerBadge(_ partnerName: String?) -> some View {
        Label(partnerName ?? "À deux", systemImage: "person.fill")
            .labelStyle(BadgeLabelStyle())
            .font(TotemFont.badge)
            .foregroundStyle(theme.colors.text)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .overlay(Capsule().strokeBorder(theme.colors.text.opacity(0.4), lineWidth: 1))
            .fixedSize()
            .accessibilityLabel("\(partnerName ?? "À deux") libre")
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
            VStack(alignment: .leading, spacing: theme.space.grid) {
                SectionTitle(title: "État des sites") {
                    DemoBadgeIfNeeded(mode: sites.mode)
                    if !sites.statuses.isEmpty {
                        Button {
                            Task { await services.sites.checkNow() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(theme.colors.textMuted)
                                .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(sites.isChecking)
                        .accessibilityLabel("Vérifier les sites maintenant")
                        // Zone tactile de 60 pt qui déborde sur la marge de la carte : l'en-tête garde la hauteur
                        // de ses voisins, et les trois titres de la rangée restent alignés.
                        .padding(.vertical, -16)
                        .padding(.trailing, -16)
                    }
                }
                if sites.statuses.isEmpty {
                    Text("Ajouter des sites dans Réglages, Agenda et travail.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                    Button("Ouvrir les Réglages") { services.router.presentSettings(.work) }
                        .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                } else {
                    ForEach(sites.statuses) { status in
                        SiteRow(status: status, format: format, now: now)
                    }
                    if sites.isChecking {
                        Text("Vérification en cours…")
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
            // Pas encore vérifié : un anneau vide plutôt qu'un point, pour ne pas le confondre avec « en ligne ».
            Circle()
                .fill(status.light == .unknown ? Color.clear : color)
                .overlay { Circle().strokeBorder(color, lineWidth: status.light == .unknown ? 2 : 0) }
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
        // En ligne : point neutre. Seuls les sites à surveiller se colorent, en orange ou en rouge.
        case .up: theme.colors.textMuted
        case .suspect: theme.colors.warning
        case .down: theme.colors.danger
        }
    }
}

/// Picto et texte serrés, pour une pastille de 22 pt.
private struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}
