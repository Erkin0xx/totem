import SwiftUI

/// Dimensions de l'accueil, calées sur l'iPad 1024 x 768 pt (spécification « liquid glass noir »).
enum HomeLayout {
    /// Date, horloge et pastilles.
    static let headerHeight: CGFloat = 96
    /// Parts de la rangée 1 : lampes (large) et colonne étroite.
    static let firstRow: [CGFloat] = [1.35, 1]
    static let secondRow: [CGFloat] = [1, 1, 1]
    /// Pastille « +N » des cartes repliées, en bas de la colonne étroite.
    static let foldedPillHeight: CGFloat = 44
}

/// Accueil : la mise en page appartient au socle, chaque carte à son domaine. L'ordre et la visibilité
/// des cartes suivent le moment (`HomeLayoutRules`) ; leur place suit le gabarit (`HomeGridFit`) : lampes
/// dans l'emplacement large, messages et agenda dans la première colonne du bas, les autres cartes de la
/// colonne secondaire coulent dans les emplacements restants. Tout tient sur un écran, sans défilement.
/// Pas de fondu entre deux moments : rien ne bouge dans le verre sur l'A10.
struct HomePage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var foldedSlots: Set<HomeCardSlot> = []
    @State private var showsFolded = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            let plan = HomeLayoutRules.plan(for: services.ambiance.displayedMoment(at: context.date))
            let folded = (plan.main + plan.side).filter(foldedSlots.contains)
            HomeGridLayout(spacing: theme.space.gutter, headerHeight: HomeLayout.headerHeight) {
                HomeHeader()
                    .layoutValue(key: HomeGridRole.self, value: .header)
                ForEach(plan.main) { slot in
                    card(slot)
                        .layoutValue(key: HomeGridRole.self, value: slot == .lights ? .wide : .main)
                }
                ForEach(plan.side) { slot in
                    card(slot)
                        .layoutValue(key: HomeGridRole.self, value: .flow)
                        .layoutValue(key: HomeSlotPriority.self, value: isDatedToday(slot, now: context.date))
                }
                HomeFoldedPill(count: folded.count) { showsFolded = true }
                    .layoutValue(key: HomeGridRole.self, value: .foldedPill)
            }
            .coordinateSpace(.named(HomeGridLayout.space))
            .environment(\.cardFillsHeight, true)
            .sheet(isPresented: $showsFolded) {
                HomeFoldedSheet(slots: folded) { slotView($0) }
                    .environment(services)
                    .environment(\.theme, theme)
                    .onHomeReturn { showsFolded = false }
            }
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.top, 20)
        .padding(.bottom, 36)
    }

    private func card(_ slot: HomeCardSlot) -> some View {
        let isFolded = foldedSlots.contains(slot)
        // Cadre souple : hauteur idéale à la mesure, zéro (donc invisible) si la carte est sans objet. Une carte
        // repliée est posée hors de l'écran par le gabarit ; elle le signale ici pour la pastille « +N ». Pas
        // d'opacité nulle pour la cacher : une vue transparente ne signale plus ses changements de position.
        return slotView(slot)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .accessibilityHidden(isFolded)
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.frame(in: .named(HomeGridLayout.space)).minX >= HomeGridLayout.foldedOffset / 2
            } action: { folded in
                if folded { foldedSlots.insert(slot) } else { foldedSlots.remove(slot) }
            }
            // En dernier : une valeur de gabarit posée sous un autre modificateur n'atteint pas le gabarit.
            .layoutValue(key: HomeSlotFlexible.self, value: slot.isFlexible)
    }

    /// Carte datée du jour, placée avant les autres : anniversaire aujourd'hui, bacs à sortir, match en direct.
    private func isDatedToday(_ slot: HomeCardSlot, now: Date) -> Bool {
        let time = services.environment.time
        switch slot {
        case .bins:
            return BinRules.reminder(services.settings.value.bins, now: now, time: time) != nil
        case .birthdays:
            return services.contacts.upcomingBirthdays.contains { time.isSameDay($0.date, now) }
        case .sport:
            let data = services.sport.data
            if case .live = SportAgenda.homeContent(now: now, calendar: data.calendar, games: data.rugbyGames, time: time) {
                return true
            }
            return false
        default:
            return false
        }
    }

    @ViewBuilder
    private func slotView(_ slot: HomeCardSlot) -> some View {
        switch slot {
        case .messages: HomeMessagesBanner()
        case .today: HomeSunCard(variant: .morning)
        case .lights: HomeLightsSection()
        case .agenda: HomeAgendaCard()
        case .music: HomeMusicCard()
        case .sunsetSky: HomeSunCard(variant: .evening)
        case .bins: HomeBinCard()
        case .birthdays: HomeBirthdaysCard()
        case .energy: HomeEnergyCard()
        case .trips: HomeTripsCard()
        case .sport: HomeSportCard()
        case .health: HomeHealthCard()
        case .importantDates: HomeImportantDatesCard()
        case .waze: HomeWazeCard()
        case .outings: HomeOutingsCard()
        }
    }
}

/// Pastille « +N » : les cartes que le gabarit a dû replier. Rien si aucune.
private struct HomeFoldedPill: View {
    @Environment(\.theme) private var theme
    let count: Int
    let open: () -> Void

    var body: some View {
        if count > 0 {
            Button(action: open) {
                Text("+\(count)")
                    .font(TotemFont.bodyStrong.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
                    .padding(.horizontal, 18)
                    .frame(minWidth: theme.space.minTouch, minHeight: HomeLayout.foldedPillHeight)
                    .glass(Capsule(), role: .control)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(count == 1 ? "Une carte de plus" : "\(count) cartes de plus")
            .accessibilityHint("Ouvre les cartes qui ne tiennent pas sur l'accueil")
        }
    }
}

/// Feuille des cartes repliées : seule entrée de l'énergie et de la santé quand l'accueil est plein.
private struct HomeFoldedSheet<CardView: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let slots: [HomeCardSlot]
    @ViewBuilder let card: (HomeCardSlot) -> CardView

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.section) {
            HStack {
                Text("Autres cartes")
                    .font(TotemFont.title)
                    .foregroundStyle(theme.colors.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Fermer") { dismiss() }
                    .buttonStyle(SurfaceButtonStyle())
            }
            FlatGlassScrollView {
                VStack(spacing: theme.space.gutter) {
                    ForEach(slots) { slot in
                        card(slot)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(theme.space.screen)
        .background(theme.colors.background.ignoresSafeArea())
    }
}

/// Date et heure, lisibles à 3 m, puis les pastilles météo. La droite reste libre pour les boutons du chrome.
struct HomeHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .bottom, spacing: theme.space.gutter) {
            TimelineView(.everyMinute) { context in
                let format = FrenchFormat(time: services.environment.time)
                VStack(alignment: .leading, spacing: 0) {
                    Text(format.longDate(context.date))
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                    Text(format.clock(context.date))
                        .font(TotemFont.display)
                        .tracking(theme.typography.displayTracking)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityLabel("Il est \(format.clock(context.date))")
                }
            }
            Spacer(minLength: 8)
            HomeWeatherPills()
            Color.clear.frame(width: PageChrome.reservedWidth(theme), height: 1)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

// MARK: Gabarit

/// Rôle d'une vue dans le gabarit de l'accueil.
enum HomeGridRole: LayoutValueKey {
    case header, wide, main, flow, foldedPill

    static let defaultValue = HomeGridRole.flow
}

private struct HomeSlotFlexible: LayoutValueKey {
    static let defaultValue = false
}

/// Carte datée du jour, placée avant les autres.
private struct HomeSlotPriority: LayoutValueKey {
    static let defaultValue = false
}

/// Pose l'en-tête puis les deux rangées selon `HomeGridFit`. Chaque carte est mesurée à la largeur de la colonne
/// qu'elle viserait ; une carte sans objet mesure zéro et ne prend pas de place. Une carte qui ne tient nulle part
/// est posée hors de l'écran (`foldedOffset`), jamais coupée ; la pastille « +N » prend alors le bas de la colonne
/// étroite.
struct HomeGridLayout: Layout {
    static let space = "homeGrid"
    /// Abscisse des cartes repliées, loin à droite de l'écran.
    static let foldedOffset: CGFloat = 10_000

    var spacing: CGFloat
    var headerHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let rowsTop = bounds.minY + headerHeight + spacing
        let rowHeight = max(0, (bounds.height - headerHeight - 2 * spacing) / 2)
        let tallHeight = rowHeight * 2 + spacing

        let wide = subviews.indices.filter { subviews[$0][HomeGridRole.self] == .wide }
        let main = subviews.indices.filter { subviews[$0][HomeGridRole.self] == .main }
        let flow = subviews.indices.filter { subviews[$0][HomeGridRole.self] == .flow }
        let pill = subviews.indices.first { subviews[$0][HomeGridRole.self] == .foldedPill }

        let narrowWidth = HomeGridFit.widths(total: width, fractions: HomeLayout.firstRow, used: [true, true],
                                             spacing: spacing)[1]
        let columnWidth = HomeGridFit.widths(total: width, fractions: HomeLayout.secondRow, used: [true, true, true],
                                             spacing: spacing)[0]
        func ideal(_ index: Int, _ columnWidth: CGFloat) -> CGFloat? {
            if subviews[index][HomeSlotFlexible.self] { return nil }
            return subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
        }

        let flowIdeals = flow.map { [ideal($0, narrowWidth), ideal($0, columnWidth), ideal($0, columnWidth)] }
        let flowPriority = flow.map { subviews[$0][HomeSlotPriority.self] }
        let mainIdeals = main.map { [ideal($0, columnWidth)] }
        func flowFit(_ heights: [CGFloat]) -> HomeGridFit.Fit {
            HomeGridFit.fit(ideals: flowIdeals, priority: flowPriority, heights: heights, spacing: spacing)
        }
        func mainFit(_ height: CGFloat) -> HomeGridFit.Fit {
            HomeGridFit.fit(ideals: mainIdeals, heights: [height], spacing: spacing)
        }
        let wideIndex = wide.first { (ideal($0, width) ?? 1) > HomeGridFit.emptyThreshold }

        var flowHeights = [rowHeight, rowHeight, rowHeight]
        var mainHeight = rowHeight
        var flowResult = flowFit(flowHeights)
        var mainResult = mainFit(mainHeight)
        let hasFolded = pill != nil && !(flowResult.folded.isEmpty && mainResult.folded.isEmpty)
        let firstRowUsed = wideIndex != nil || !flowResult.columns[0].isEmpty || hasFolded
        let secondRowUsed = !mainResult.columns[0].isEmpty || !flowResult.columns[1].isEmpty
            || !flowResult.columns[2].isEmpty
        var firstRowHeight = rowHeight
        var secondRowTop = rowsTop + rowHeight + spacing
        if !secondRowUsed {
            firstRowHeight = tallHeight
            flowHeights = [tallHeight, 0, 0]
        } else if !firstRowUsed {
            secondRowTop = rowsTop
            mainHeight = tallHeight
            flowHeights = [0, tallHeight, tallHeight]
        }
        flowResult = flowFit(flowHeights)
        mainResult = mainFit(mainHeight)
        var showsPill = pill != nil && !(flowResult.folded.isEmpty && mainResult.folded.isEmpty) && flowHeights[0] > 0
        if showsPill {
            flowHeights[0] = max(0, flowHeights[0] - HomeLayout.foldedPillHeight - spacing)
            flowResult = flowFit(flowHeights)
            showsPill = !(flowResult.folded.isEmpty && mainResult.folded.isEmpty)
        }

        var placed = Set<Int>()
        func place(_ index: Int, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
            placed.insert(index)
            subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: width, height: height))
        }
        func place(_ slots: [HomeGridFit.Slot], from indices: [Int], x: CGFloat, top: CGFloat, width: CGFloat) {
            for slot in slots {
                place(indices[slot.item], x: x, y: top + slot.y, width: width, height: slot.height)
            }
        }

        if let header = subviews.indices.first(where: { subviews[$0][HomeGridRole.self] == .header }) {
            place(header, x: bounds.minX, y: bounds.minY, width: width, height: headerHeight)
        }

        let narrowUsed = !flowResult.columns[0].isEmpty || showsPill
        let first = HomeGridFit.widths(total: width, fractions: HomeLayout.firstRow,
                                       used: [wideIndex != nil, narrowUsed], spacing: spacing)
        if let wideIndex {
            place(wideIndex, x: bounds.minX, y: rowsTop, width: first[0], height: firstRowHeight)
        }
        let narrowX = bounds.minX + (first[0] > 0 ? first[0] + spacing : 0)
        place(flowResult.columns[0], from: flow, x: narrowX, top: rowsTop, width: first[1])
        if let pill, showsPill {
            let size = subviews[pill].sizeThatFits(.unspecified)
            place(pill, x: narrowX + first[1] - size.width, y: rowsTop + firstRowHeight - size.height,
                  width: size.width, height: size.height)
        }

        let secondColumns: [[HomeGridFit.Slot]] = [mainResult.columns[0], flowResult.columns[1], flowResult.columns[2]]
        let second = HomeGridFit.widths(total: width, fractions: HomeLayout.secondRow,
                                        used: secondColumns.map { !$0.isEmpty }, spacing: spacing)
        var x = bounds.minX
        for (column, slots) in secondColumns.enumerated() where second[column] > 0 {
            place(slots, from: column == 0 ? main : flow, x: x, top: secondRowTop, width: second[column])
            x += second[column] + spacing
        }

        let folded = Set(flowResult.folded.map { flow[$0] } + mainResult.folded.map { main[$0] })
        for index in subviews.indices where !placed.contains(index) {
            let origin = folded.contains(index) || index == pill
                ? CGPoint(x: bounds.maxX + Self.foldedOffset, y: bounds.minY) : bounds.origin
            subviews[index].place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: 0, height: 0))
        }
    }
}
