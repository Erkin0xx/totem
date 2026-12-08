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
/// colonne secondaire coulent dans les emplacements restants. Tout tient sur un écran, sans défilement.
/// Pas de fondu entre deux moments : rien ne bouge dans le verre sur l'A10.
struct HomePage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let plan = HomeLayoutRules.plan(for: services.ambiance.displayedMoment(at: context.date))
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
                }
            }
            .environment(\.cardFillsHeight, true)
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.top, 20)
        .padding(.bottom, 36)
    }

    private func card(_ slot: HomeCardSlot) -> some View {
        // Cadre souple : hauteur idéale à la mesure, zéro (donc invisible) si le gabarit la replie.
        slotView(slot)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
            .layoutValue(key: HomeSlotFlexible.self, value: slot.isFlexible)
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
        case .outings: HomeOutingsCard()
        case .waze: HomeWazeCard()
        }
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
    case header, wide, main, flow

    static let defaultValue = HomeGridRole.flow
}

private struct HomeSlotFlexible: LayoutValueKey {
    static let defaultValue = false
}

/// Pose l'en-tête puis les deux rangées selon `HomeGridFit`. Chaque carte est mesurée à la largeur de la colonne
/// qu'elle viserait ; une carte sans objet mesure zéro et ne prend pas de place, une carte qui ne tient plus est
/// repliée à taille nulle, jamais coupée ni poussée hors de l'écran.
struct HomeGridLayout: Layout {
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

        let narrowWidth = HomeGridFit.widths(total: width, fractions: HomeLayout.firstRow, used: [true, true],
                                             spacing: spacing)[1]
        let columnWidth = HomeGridFit.widths(total: width, fractions: HomeLayout.secondRow, used: [true, true, true],
                                             spacing: spacing)[0]
        func ideal(_ index: Int, _ columnWidth: CGFloat) -> CGFloat? {
            if subviews[index][HomeSlotFlexible.self] { return nil }
            return subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
        }

        let flowIdeals = flow.map { [ideal($0, narrowWidth), ideal($0, columnWidth), ideal($0, columnWidth)] }
        let mainIdeals = main.map { [ideal($0, columnWidth)] }
        var flowColumns = HomeGridFit.columns(ideals: flowIdeals, columnCount: 3, height: rowHeight, spacing: spacing)
        var mainColumn = HomeGridFit.columns(ideals: mainIdeals, columnCount: 1, height: rowHeight, spacing: spacing)[0]
        let wideIndex = wide.first { (ideal($0, width) ?? 1) > HomeGridFit.emptyThreshold }

        let firstRowUsed = wideIndex != nil || !flowColumns[0].isEmpty
        let secondRowUsed = !mainColumn.isEmpty || !flowColumns[1].isEmpty || !flowColumns[2].isEmpty
        var firstRowHeight = rowHeight
        var secondRowTop = rowsTop + rowHeight + spacing
        if !secondRowUsed {
            firstRowHeight = tallHeight
            flowColumns[0] = HomeGridFit.columns(ideals: flowIdeals.map { [$0[0]] }, columnCount: 1,
                                                 height: tallHeight, spacing: spacing)[0]
        } else if !firstRowUsed {
            secondRowTop = rowsTop
            mainColumn = HomeGridFit.columns(ideals: mainIdeals, columnCount: 1, height: tallHeight, spacing: spacing)[0]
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

        let first = HomeGridFit.widths(total: width, fractions: HomeLayout.firstRow,
                                       used: [wideIndex != nil, !flowColumns[0].isEmpty], spacing: spacing)
        if let wideIndex {
            place(wideIndex, x: bounds.minX, y: rowsTop, width: first[0], height: firstRowHeight)
        }
        place(flowColumns[0], from: flow, x: bounds.minX + (first[0] > 0 ? first[0] + spacing : 0), top: rowsTop,
              width: first[1])

        let secondColumns: [[HomeGridFit.Slot]] = [mainColumn, flowColumns[1], flowColumns[2]]
        let second = HomeGridFit.widths(total: width, fractions: HomeLayout.secondRow,
                                        used: secondColumns.map { !$0.isEmpty }, spacing: spacing)
        var x = bounds.minX
        for (column, slots) in secondColumns.enumerated() where second[column] > 0 {
            place(slots, from: column == 0 ? main : flow, x: x, top: secondRowTop, width: second[column])
            x += second[column] + spacing
        }

        for index in subviews.indices where !placed.contains(index) {
            subviews[index].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: 0, height: 0))
        }
    }
}
