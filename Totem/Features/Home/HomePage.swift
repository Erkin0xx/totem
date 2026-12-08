import SwiftUI

/// Dimensions de l'accueil, calées sur l'iPad 1024 x 768 pt (spécification « liquid glass noir »).
enum HomeLayout {
    /// Date, horloge et pastilles.
    static let headerHeight: CGFloat = 96
    /// Parts de la rangée 1 : lampes (large) et colonne étroite.
    static let firstRow: [CGFloat] = [1.35, 1]
    static let secondRow: [CGFloat] = [1, 1, 1]
}

/// Accueil : la mise en page appartient au socle, chaque carte à son domaine. L'ordre et la visibilité
/// des cartes suivent le moment (`HomeLayoutRules`) ; leur place suit le gabarit (`HomeGridFit`) : lampes
/// dans l'emplacement large, messages et agenda dans la première colonne du bas, les autres cartes de la
/// colonne secondaire coulent dans les emplacements restants. Tout tient sur un écran, sans défilement ; ce qui
/// ne tient pas est replié derrière la pastille « +N » de l'en-tête.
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
                HomeHeader(foldedCount: folded.count) { showsFolded = true }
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
            }
            .coordinateSpace(.named(HomeGridLayout.space))
            .environment(\.cardFillsHeight, true)
            .sheet(isPresented: $showsFolded) {
                HomeFoldedSheet(slots: folded) { slotView($0) }
                    .environment(services)
                    .environment(\.theme, theme)
                    .presentationBackground(theme.colors.elevated)
                    .onHomeReturn { showsFolded = false }
            }
            .onChange(of: folded.isEmpty) { _, isEmpty in
                if !isEmpty, DebugLaunch.opensFoldedSheet { showsFolded = true }
            }
        }
        .pageInsets(theme)
    }

    private func card(_ slot: HomeCardSlot) -> some View {
        let isFolded = foldedSlots.contains(slot)
        // Cadre souple : hauteur idéale à la mesure, zéro (donc invisible) si la carte est sans objet. Une carte
        // repliée est posée hors de l'écran par le gabarit ; elle le signale ici pour la pastille « +N ». Pas
        // d'opacité nulle pour la cacher : une vue transparente ne signale plus ses changements de position.
        // Hors de l'écran, elle passe en aplat : un flou que personne ne voit coûterait quand même sur l'A10.
        return slotView(slot)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .environment(\.flattensGlass, isFolded)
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

/// Pastille « +N » de l'en-tête : les cartes que le gabarit a dû replier. Rien si aucune.
private struct HomeFoldedPill: View {
    @Environment(\.theme) private var theme
    let count: Int
    let open: () -> Void

    var body: some View {
        if count > 0 {
            let shape = RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
            Button(action: open) {
                InfoPill(value: "+\(count)", systemImage: "rectangle.stack.fill", symbolTint: theme.colors.textMuted)
            }
            .buttonStyle(GlassPressStyle(shape: shape))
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
    }
}

/// Date et heure, lisibles à 3 m, puis les pastilles météo et la pastille « +N » des cartes repliées.
struct HomeHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    var foldedCount = 0
    var openFolded: () -> Void = {}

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
            HStack(spacing: theme.space.grid) {
                HomeWeatherPills()
                HomeFoldedPill(count: foldedCount, open: openFolded)
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

// MARK: Gabarit

/// Rôle d'une vue dans le gabarit de l'accueil.
enum HomeGridRole: LayoutValueKey {
    case header, wide, main, flow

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
/// est posée hors de l'écran (`foldedOffset`), à la largeur d'une colonne et à sa hauteur idéale, jamais coupée.
///
/// Une colonne vide cède sa largeur aux autres : les cartes sont alors posées plus larges qu'à la première mesure,
/// et un texte qui passait sur deux lignes tient sur une. Le placement est donc refait une fois aux largeurs
/// réelles, et gardé s'il occupe les mêmes largeurs ; sinon on garde la première mesure, plus étroite, qui
/// laisse du vide mais ne coupe rien.
struct HomeGridLayout: Layout {
    static let space = "homeGrid"
    /// Abscisse des cartes repliées, loin à droite de l'écran.
    static let foldedOffset: CGFloat = 10_000

    var spacing: CGFloat
    var headerHeight: CGFloat

    /// Placement des cartes pour des largeurs de mesure données.
    private struct Placement {
        /// Largeurs de mesure : colonne étroite de la rangée 1, puis les trois colonnes de la rangée 2.
        var measured: [CGFloat]
        var flow: HomeGridFit.Fit
        var main: HomeGridFit.Fit
        var firstRowHeight: CGFloat
        /// Décalage de la rangée 2 sous le haut des rangées (0 si la rangée 1 est vide).
        var secondRowOffset: CGFloat
        /// Largeurs réelles : rangée 1 (lampes, étroite) et rangée 2 ; 0 pour une colonne vide.
        var first: [CGFloat]
        var second: [CGFloat]

        var actual: [CGFloat] { [first[1]] + second }
        var isMeasuredAtActualWidths: Bool { HomeGridFit.isMeasuredAtActualWidths(measured: measured, actual: actual) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let rowsTop = bounds.minY + headerHeight + spacing
        let rowHeight = max(0, (bounds.height - headerHeight - 2 * spacing) / 2)

        let wide = subviews.indices.filter { subviews[$0][HomeGridRole.self] == .wide }
        let main = subviews.indices.filter { subviews[$0][HomeGridRole.self] == .main }
        let flow = subviews.indices.filter { subviews[$0][HomeGridRole.self] == .flow }

        // Toutes les colonnes occupées : les largeurs les plus étroites possibles.
        let narrowWidth = HomeGridFit.widths(total: width, fractions: HomeLayout.firstRow, used: [true, true],
                                             spacing: spacing)[1]
        let columnWidth = HomeGridFit.widths(total: width, fractions: HomeLayout.secondRow, used: [true, true, true],
                                             spacing: spacing)[0]
        func measure(_ index: Int, _ columnWidth: CGFloat) -> CGSize {
            subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
        }
        // Une carte plus large que la colonne (contenu de largeur fixe) n'y tient pas : elle irait déborder sur
        // sa voisine. Elle cherche une autre colonne, sinon elle est repliée.
        func ideal(_ index: Int, _ columnWidth: CGFloat) -> CGFloat? {
            if subviews[index][HomeSlotFlexible.self] { return nil }
            let size = measure(index, columnWidth)
            return size.width > columnWidth + HomeGridFit.emptyThreshold ? .infinity : size.height
        }
        let wideIndex = wide.first { (ideal($0, width) ?? 1) > HomeGridFit.emptyThreshold }
        let flowPriority = flow.map { subviews[$0][HomeSlotPriority.self] }

        func placement(measured: [CGFloat]) -> Placement {
            let flowIdeals = flow.map { [ideal($0, measured[0]), ideal($0, measured[2]), ideal($0, measured[3])] }
            let mainIdeals = main.map { [ideal($0, measured[1])] }
            func flowFit(_ heights: [CGFloat]) -> HomeGridFit.Fit {
                HomeGridFit.fit(ideals: flowIdeals, priority: flowPriority, heights: heights, spacing: spacing)
            }
            func mainFit(_ height: CGFloat) -> HomeGridFit.Fit {
                HomeGridFit.fit(ideals: mainIdeals, heights: [height], spacing: spacing)
            }
            // Une rangée vide cède sa hauteur à l'autre.
            let flowAlone = flowFit(Array(repeating: rowHeight, count: 3)).columns
            let rows = HomeGridFit.rows(rowHeight: rowHeight, spacing: spacing,
                                        firstRowUsed: wideIndex != nil || !flowAlone[0].isEmpty,
                                        secondRowUsed: !mainFit(rowHeight).columns[0].isEmpty
                                            || !flowAlone[1].isEmpty || !flowAlone[2].isEmpty)
            let flowResult = flowFit(rows.flowHeights)
            let mainResult = mainFit(rows.mainHeight)
            let first = HomeGridFit.widths(total: width, fractions: HomeLayout.firstRow,
                                           used: [wideIndex != nil, !flowResult.columns[0].isEmpty], spacing: spacing)
            let secondColumns = [mainResult.columns[0], flowResult.columns[1], flowResult.columns[2]]
            let second = HomeGridFit.widths(total: width, fractions: HomeLayout.secondRow,
                                            used: secondColumns.map { !$0.isEmpty }, spacing: spacing)
            return Placement(measured: measured, flow: flowResult, main: mainResult,
                             firstRowHeight: rows.firstRowHeight, secondRowOffset: rows.secondRowOffset,
                             first: first, second: second)
        }

        let nominal = placement(measured: [narrowWidth, columnWidth, columnWidth, columnWidth])
        var chosen = nominal
        if !nominal.isMeasuredAtActualWidths {
            let remeasured = placement(measured: HomeGridFit.remeasureWidths(measured: nominal.measured,
                                                                              actual: nominal.actual))
            if remeasured.isMeasuredAtActualWidths { chosen = remeasured }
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

        let first = chosen.first
        if let wideIndex {
            place(wideIndex, x: bounds.minX, y: rowsTop, width: first[0], height: chosen.firstRowHeight)
        }
        let narrowX = bounds.minX + (first[0] > 0 ? first[0] + spacing : 0)
        place(chosen.flow.columns[0], from: flow, x: narrowX, top: rowsTop, width: first[1])

        let secondColumns: [[HomeGridFit.Slot]] = [chosen.main.columns[0], chosen.flow.columns[1],
                                                   chosen.flow.columns[2]]
        var x = bounds.minX
        for (column, slots) in secondColumns.enumerated() where chosen.second[column] > 0 {
            place(slots, from: column == 0 ? main : flow, x: x, top: rowsTop + chosen.secondRowOffset,
                  width: chosen.second[column])
            x += chosen.second[column] + spacing
        }

        // Une carte repliée garde une taille de carte, hors de l'écran : pas de mise en page écrasée à zéro.
        let folded = Set(chosen.flow.folded.map { flow[$0] } + chosen.main.folded.map { main[$0] })
        for index in subviews.indices where !placed.contains(index) {
            if folded.contains(index) {
                let height = subviews[index][HomeSlotFlexible.self] ? HomeGridFit.flexibleMinimum
                    : measure(index, columnWidth).height
                subviews[index].place(at: CGPoint(x: bounds.maxX + Self.foldedOffset, y: bounds.minY),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(width: columnWidth, height: height))
            } else {
                subviews[index].place(at: bounds.origin, anchor: .topLeading,
                                      proposal: ProposedViewSize(width: 0, height: 0))
            }
        }
    }
}
