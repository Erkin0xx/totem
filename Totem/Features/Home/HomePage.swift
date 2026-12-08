import SwiftUI

/// Dimensions de l'accueil, calées sur l'iPad 1024 x 768 pt.
enum HomeLayout {
    static let rightColumnWidth: CGFloat = 340
    static let chromeHeight: CGFloat = 60
    /// Bascule entre deux moments : un fondu lent, sans rebond.
    static let momentAnimation = Animation.easeInOut(duration: 0.6)
}

/// Accueil : la mise en page appartient au socle, chaque carte à son domaine. L'ordre et la visibilité
/// des cartes suivent le moment (`HomeLayoutRules`), et tout tient toujours sur un écran sans défilement.
struct HomePage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { context in
            let plan = HomeLayoutRules.plan(for: services.ambiance.displayedMoment(at: context.date))
            HStack(alignment: .top, spacing: theme.space.column) {
                HomeColumnLayout(spacing: theme.space.section) {
                    HomeHeader()
                    ForEach(plan.main) { slot in
                        card(slot)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                HomeColumnLayout(spacing: 16) {
                    Color.clear.frame(height: HomeLayout.chromeHeight - 16)
                    ForEach(plan.side) { slot in
                        card(slot)
                    }
                }
                .frame(width: HomeLayout.rightColumnWidth)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .animation(reduceMotion ? nil : HomeLayout.momentAnimation, value: plan)
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.top, 20)
        .padding(.bottom, 36)
    }

    private func card(_ slot: HomeCardSlot) -> some View {
        // Cadre souple : hauteur idéale à la mesure, zéro (donc invisible) si la colonne la replie.
        slotView(slot)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
            .layoutValue(key: HomeSlotFlexible.self, value: slot.isFlexible)
            .transition(.opacity)
    }

    @ViewBuilder
    private func slotView(_ slot: HomeCardSlot) -> some View {
        switch slot {
        case .messages: HomeMessagesBanner()
        case .today: HomeTodayCard()
        case .lights: HomeLightsSection()
        case .agenda: HomeAgendaCard()
        case .music: HomeMusicCard()
        case .sunsetSky: HomeSunsetCard()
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

/// Date et heure, lisibles à 2 m, puis les pastilles météo.
struct HomeHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            TimelineView(.everyMinute) { context in
                let format = FrenchFormat(time: services.environment.time)
                VStack(alignment: .leading, spacing: 0) {
                    Text(format.longDate(context.date))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                    Text(format.clock(context.date))
                        .font(TotemFont.clock)
                        .tracking(-2)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityLabel("Il est \(format.clock(context.date))")
                }
            }
            Spacer(minLength: 8)
            HomeWeatherPills()
        }
    }
}

// MARK: Colonne

private struct HomeSlotFlexible: LayoutValueKey {
    static let defaultValue = false
}

/// Colonne de l'accueil : chaque carte à sa hauteur idéale, dans l'ordre ; la carte souple (l'agenda)
/// prend le reste. Une carte qui ne tient plus est repliée à hauteur nulle, jamais coupée ni poussée
/// hors de l'écran : l'accueil ne défile pas.
struct HomeColumnLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let ideals: [CGFloat?] = subviews.map { subview in
            subview[HomeSlotFlexible.self] ? nil : subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        let heights = HomeColumnFit.heights(ideals: ideals, available: bounds.height, spacing: spacing)
        var y = bounds.minY
        for (subview, height) in zip(subviews, heights) {
            subview.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: height))
            if height > 0 { y += height + spacing }
        }
    }
}

/// Calcul de la colonne, séparé de SwiftUI pour être testé.
enum HomeColumnFit {
    /// Hauteur minimale d'une carte souple ; en dessous, elle est repliée.
    static let flexibleMinimum: CGFloat = 140
    /// Une carte vide (rien à rappeler) mesure zéro et ne prend pas d'espacement.
    static let emptyThreshold: CGFloat = 0.5

    /// Hauteurs dans l'ordre des cartes ; `nil` en entrée marque une carte souple, 0 en sortie une carte repliée.
    static func heights(ideals: [CGFloat?], available: CGFloat, spacing: CGFloat) -> [CGFloat] {
        var heights = [CGFloat](repeating: 0, count: ideals.count)
        var flexible: [Int] = []
        var used: CGFloat = 0
        var shown = 0
        for (index, ideal) in ideals.enumerated() {
            let need = ideal ?? flexibleMinimum
            guard need > emptyThreshold else { continue }
            let gap: CGFloat = shown > 0 ? spacing : 0
            guard used + gap + need <= available + emptyThreshold else { continue }
            used += gap + need
            shown += 1
            heights[index] = need
            if ideal == nil { flexible.append(index) }
        }
        if !flexible.isEmpty {
            let extra = max(0, available - used) / CGFloat(flexible.count)
            for index in flexible { heights[index] += extra }
        }
        return heights
    }
}
