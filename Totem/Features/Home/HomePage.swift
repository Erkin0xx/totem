import SwiftUI

/// Accueil : la mise en page appartient au socle, chaque carte à son domaine. L'ordre et la visibilité
/// des cartes suivent le moment (`HomeLayoutRules`) ; leur place suit le gabarit (`HomeGridFit`, décision 029) :
/// lampes dans l'emplacement large de la rangée 1, agenda en semaine dans la rangée 2 avec la musique à sa droite
/// (ou en journée dans sa colonne principale, avec les messages), les autres cartes coulent dans les colonnes
/// libres. Tout tient sur un écran, sans défilement ; ce qui ne tient pas est replié derrière la pastille
/// « N de plus » de l'en-tête.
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
            let shown = Set(plan.main + plan.side).subtracting(foldedSlots)
            let format = services.settings.value.calendar.homeFormat
            HomeGridLayout(spacing: theme.space.gutter, headerHeight: HomeHeader.height, preferred: format) {
                HomeHeader(foldedCount: folded.count) { showsFolded = true }
                    .layoutValue(key: HomeGridRole.self, value: .header)
                ForEach(plan.main) { slot in
                    if slot == .agenda, format == .week {
                        card(slot, week: true)
                            .layoutValue(key: HomeGridRole.self, value: .week)
                    }
                    card(slot)
                        .layoutValue(key: HomeGridRole.self, value: slot == .lights ? .wide : .main)
                }
                ForEach(plan.side) { slot in
                    card(slot)
                        .layoutValue(key: HomeGridRole.self, value: slot == .music ? .music : .flow)
                        .layoutValue(key: HomeSlotPriority.self, value: isDatedToday(slot, now: context.date))
                }
                // En format Semaine, la musique accompagne la bande même aux moments où l'accueil ne la montre pas
                // (la nuit) : la rangée 2 garde sa forme. Elle ne coule pas en format Journée.
                if format == .week, plan.main.contains(.agenda), !plan.side.contains(.music) {
                    card(.music)
                        .layoutValue(key: HomeGridRole.self, value: .music)
                        .layoutValue(key: HomeSlotShowsInDay.self, value: false)
                }
            }
            .coordinateSpace(.named(HomeGridLayout.space))
            .environment(\.cardFillsHeight, true)
            .environment(\.allowedTones, ScreenColorBudget.allowed(demandedTones(shown: shown, now: context.date)))
            .sheet(isPresented: $showsFolded) {
                HomeFoldedSheet(slots: folded) { slotView($0) }
                    .environment(services)
                    .environment(\.theme, theme)
                    .environment(\.allowedTones, nil)
                    .presentationBackground(theme.colors.elevated)
                    .onHomeReturnOrCover { showsFolded = false }
            }
            .onChange(of: folded.isEmpty) { _, isEmpty in
                if !isEmpty, DebugLaunch.opensFoldedSheet { showsFolded = true }
            }
        }
        .pageInsets(theme)
    }

    /// `week` : la bande de la semaine de l'agenda, émise en plus de la carte du jour ; le gabarit pose celle du
    /// format retenu et met l'autre de côté.
    private func card(_ slot: HomeCardSlot, week: Bool = false) -> some View {
        HomeSlotCard(slot: slot, folded: $foldedSlots, tracksFolding: !week) {
            if week { HomeAgendaWeek() } else { slotView(slot) }
        }
        // En dernier : une valeur de gabarit posée sous un autre modificateur n'atteint pas le gabarit.
        .layoutValue(key: HomeSlotFlexible.self, value: !week && slot.isFlexible)
    }

    /// Couleurs d'état que demandent l'en-tête et les cartes posées à l'écran (les cartes repliées ne comptent
    /// pas). `ScreenColorBudget` n'en garde que deux ; les cartes lisent le résultat dans `allowedTones`.
    private func demandedTones(shown: Set<HomeCardSlot>, now: Date) -> [SemanticTone] {
        var tones: [SemanticTone?] = []
        if shown.contains(.energy), let summary = services.energy.summary {
            tones.append(HomeTones.energy(percent: summary.deltaPercent, isComparable: summary.isComparable))
        }
        if shown.contains(.lights) {
            tones.append(HomeTones.lights(hasProblem: lightsHaveProblem))
        }
        return tones.compactMap { $0 }
    }

    /// Pont injoignable, erreur Hue ou pièce de l'accueil injoignable : la carte des lampes montre de l'orange.
    private var lightsHaveProblem: Bool {
        let hue = services.hue
        guard hue.connection != .notConfigured else { return false }
        if hue.lastError != nil { return true }
        if case .unreachable = hue.connection { return true }
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: services.settings.value.hue.homeRoomIds)
        return rooms.contains { hue.tileState($0.id) == .unreachable }
    }

    /// Carte datée du jour, placée avant les autres : anniversaire ou date importante aujourd'hui.
    private func isDatedToday(_ slot: HomeCardSlot, now: Date) -> Bool {
        let time = services.environment.time
        switch slot {
        case .birthdays:
            return services.contacts.upcomingBirthdays.contains { time.isSameDay($0.date, now) }
        case .importantDates:
            return services.importantDates?.upcoming(now: now, withinDays: 0).contains { $0.daysUntil == 0 } ?? false
        default:
            return false
        }
    }

    @ViewBuilder
    private func slotView(_ slot: HomeCardSlot) -> some View {
        switch slot {
        case .messages: HomeMessagesBanner()
        case .today: HomeSunCard()
        case .lights: HomeLightsSection()
        case .agenda: HomeAgendaCard()
        case .music: HomeMusicCard()
        case .birthdays: HomeBirthdaysCard()
        case .energy: HomeEnergyCard()
        case .importantDates: HomeImportantDatesCard()
        case .waze: HomeWazeCard()
        }
    }
}

/// Feuille des cartes repliées : celles que le gabarit n'a pas pu placer, ouvertes par la pastille « N de plus ».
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

// MARK: Gabarit

/// Carte de l'accueil dans son cadre souple : hauteur idéale à la mesure, zéro (donc invisible) si elle est sans
/// objet. Une carte repliée est posée loin à droite par le gabarit, une variante d'agenda écartée loin à gauche ;
/// elle le signale ici (pastille « N de plus »). Pas d'opacité nulle pour la cacher : une vue transparente ne
/// signale plus ses changements de position. Hors de l'écran, elle passe en aplat : un flou que personne ne voit
/// coûterait quand même sur l'A10. L'aplat demandé par les pages en mouvement (dock, balayage) est gardé.
private struct HomeSlotCard<Content: View>: View {
    let slot: HomeCardSlot
    @Binding var folded: Set<HomeCardSlot>
    /// Faux pour la bande de la semaine : la carte du jour porte déjà l'état replié de l'agenda.
    let tracksFolding: Bool
    @ViewBuilder let content: Content
    @State var place = HomeGridLayout.Placement.shown

    var body: some View {
        // La variante d'agenda écartée (carte du jour en format Semaine, ou l'inverse) n'est pas dessinée : souple
        // et jamais mesurée par le gabarit, elle peut rester vide sans changer la mise en page.
        Group {
            if place == .unused { Color.clear } else { content }
        }
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .transformEnvironment(\.flattensGlass) { if place != .shown { $0 = true } }
        .accessibilityHidden(place != .shown)
        .onGeometryChange(for: HomeGridLayout.Placement.self) { proxy in
            HomeGridLayout.placement(ofMinX: proxy.frame(in: .named(HomeGridLayout.space)).minX)
        } action: { place in
            self.place = place
            guard tracksFolding else { return }
            if place == .folded { folded.insert(slot) } else { folded.remove(slot) }
        }
    }
}

/// Rôle d'une vue dans le gabarit de l'accueil.
enum HomeGridRole: LayoutValueKey {
    case header, wide, main, flow, week, music

    static let defaultValue = HomeGridRole.flow
}

private struct HomeSlotFlexible: LayoutValueKey {
    static let defaultValue = false
}

/// Carte datée du jour, placée avant les autres.
private struct HomeSlotPriority: LayoutValueKey {
    static let defaultValue = false
}

/// Faux pour la musique émise seulement pour accompagner la bande de la semaine.
private struct HomeSlotShowsInDay: LayoutValueKey {
    static let defaultValue = true
}

/// Pose l'en-tête puis les deux rangées selon `HomeGridFit.layout`. Chaque carte est mesurée à la largeur de la
/// colonne qu'elle viserait ; une carte sans objet mesure zéro et ne prend pas de place. Une carte qui ne tient
/// nulle part est posée hors de l'écran à droite (`foldedOffset`), à la largeur d'une colonne et à sa hauteur
/// idéale, jamais coupée ; la variante d'agenda que le format retenu n'affiche pas, hors de l'écran à gauche.
struct HomeGridLayout: Layout {
    static let space = "homeGrid"
    /// Abscisse des cartes repliées, loin à droite de l'écran (et loin à gauche pour la variante écartée).
    static let foldedOffset: CGFloat = 10_000

    enum Placement: Equatable {
        case shown, folded, unused
    }

    static func placement(ofMinX minX: CGFloat) -> Placement {
        if minX >= foldedOffset / 2 { return .folded }
        if minX <= -foldedOffset / 2 { return .unused }
        return .shown
    }

    var spacing: CGFloat
    var headerHeight: CGFloat
    var preferred: HomeAgendaFormat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let rowsTop = bounds.minY + headerHeight + spacing
        let rowsHeight = max(0, bounds.height - headerHeight - spacing)
        let cards = subviews.indices.filter { subviews[$0][HomeGridRole.self] != .header }

        // Une carte plus large que la colonne (contenu de largeur fixe) n'y tient pas : elle irait déborder sur
        // sa voisine. Elle cherche une autre colonne, sinon elle est repliée.
        func ideal(_ index: Int, _ columnWidth: CGFloat) -> CGFloat? {
            if subviews[index][HomeSlotFlexible.self] { return nil }
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
            return size.width > columnWidth + HomeGridFit.emptyThreshold ? .infinity : size.height
        }
        let items = cards.map { index -> HomeGridFit.Item in
            let role: HomeGridFit.Role = switch subviews[index][HomeGridRole.self] {
            case .wide: .wide
            case .main: .main
            case .week: .week
            case .music: .music
            case .flow, .header: .flow
            }
            return HomeGridFit.Item(role: role, isFlexible: subviews[index][HomeSlotFlexible.self],
                                    isPriority: subviews[index][HomeSlotPriority.self],
                                    showsInDayFormat: subviews[index][HomeSlotShowsInDay.self])
        }
        let layout = HomeGridFit.layout(items: items, width: width, height: rowsHeight, spacing: spacing,
                                        preferred: preferred) { item, columnWidth in ideal(cards[item], columnWidth) }

        if let header = subviews.indices.first(where: { subviews[$0][HomeGridRole.self] == .header }) {
            subviews[header].place(at: bounds.origin, anchor: .topLeading,
                                   proposal: ProposedViewSize(width: width, height: headerHeight))
        }
        let columnWidth = layout.nominalColumnWidth
        let folded = Set(layout.folded)
        let unused = Set(layout.unused)
        for (item, index) in cards.enumerated() {
            if let frame = layout.frames[item] {
                subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: rowsTop + frame.minY),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(width: frame.width, height: frame.height))
            } else if folded.contains(item) || unused.contains(item) {
                // Une carte repliée garde une taille de carte, hors de l'écran : pas de mise en page écrasée à zéro.
                let height = subviews[index][HomeSlotFlexible.self] ? HomeGridFit.flexibleMinimum
                    : subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
                let x = folded.contains(item) ? bounds.maxX + Self.foldedOffset : bounds.minX - Self.foldedOffset - width
                let proposedWidth = items[item].role == .week ? width : columnWidth
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: proposedWidth,
                                                                 height: items[item].role == .week ? 300 : height))
            } else {
                subviews[index].place(at: bounds.origin, anchor: .topLeading,
                                      proposal: ProposedViewSize(width: 0, height: 0))
            }
        }
    }
}
