import SwiftUI

/// Pages balayées à l'horizontale sur toute la largeur, dock en bas par-dessus (décision 028).
///
/// Au doigt, la page suit puis se cale (défilement par pages). Une page demandée par le code (dock, mode, retour à
/// l'accueil) arrive en glissant d'une seule page en ressort doux : pour une page lointaine, sa voisine du côté du
/// départ est posée d'abord sans animation (`PageMotion.plan`). Pendant tout mouvement, le verre des cartes passe
/// en aplat et revient à l'arrêt : sur l'A10, un flou recalculé à chaque image coûterait trop.
struct PagerView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var showsWifi = false
    @State private var dock = DockController()
    @State private var motion = PagerMotion()
    /// Page sous le défilement, liée à `scrollPosition` : c'est elle qu'on change pour défiler.
    @State private var scrolledPage: Page? = .home
    /// Page visée par un défilement lancé par le code, le temps qu'il arrive.
    @State private var target: Page?
    @State private var arrival: Task<Void, Never>?

    var body: some View {
        let router = services.router
        let isDockAllowed = DockRules.isAllowed(isGuestActive: services.modes.isActive(.guest),
                                                isGoodNightActive: services.modes.isActive(.goodNight))
        // Le glissement depuis le bas n'agit que sur un dock permis, non épinglé, sans fenêtre par-dessus les pages.
        let canSwipe = isDockAllowed && !dock.isPinned && !showsWifi && !router.isBlackout
        ZStack {
            let wifi = $showsWifi
            pages(router: router)
                // Un toucher sur la page referme le dock, comme dans iPadOS ; le toucher agit quand même.
                .simultaneousGesture(TapGesture().onEnded { dock.hide() })
                .environment(\.showGuestWifi, GuestWifiAction { wifi.wrappedValue = true })
            DockOverlay(dock: dock, current: router.page ?? .home, select: { router.page = $0 },
                        showWifi: { showsWifi = true })
        }
        .background {
            DockSwipeGesture(dock: dock, isEnabled: canSwipe)
        }
        .ignoresSafeArea()
        .modifier(DockEdgeDeferral(dock: dock, canSwipe: canSwipe))
        .overlay {
            if showsWifi {
                WifiQRPopup { showsWifi = false }
            }
        }
        .onHomeReturnOrCover { showsWifi = false }
        .onAppear {
            if DebugLaunch.opensWifiQR { showsWifi = true }
            dock.clock = services.environment.clock
        }
        .onChange(of: isDockAllowed, initial: true) { _, allowed in dock.isAllowed = allowed }
        .onChange(of: voiceOver, initial: true) { _, voiceOver in
            // VoiceOver : le dock reste montré, plutôt que d'obliger à retrouver la poignée.
            dock.isPinned = voiceOver || DebugLaunch.dock == .visible
        }
        .onChange(of: services.settings.value.screens.dockHideAfterSeconds, initial: true) { _, seconds in
            dock.delay = DockRules.hideDelay(seconds: seconds)
        }
    }

    private func pages(router: AppRouter) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Page.allCases) { page in
                        ThemedPage(page: page)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(page)
                    }
                }
                .scrollTargetLayout()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .scrollView).minX
                } action: { _ in
                    motion.noteMovement()
                }
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolledPage)
            .scrollIndicators(.hidden)
            .environment(\.flattensGlass, motion.isMoving || target != nil)
            // Au lancement, la liaison seule ne pose pas toujours la page de départ : on force le défilement.
            .onAppear {
                let page = router.page ?? .home
                proxy.scrollTo(page)
                scrolledPage = page
            }
            .onChange(of: router.page) { _, page in
                guard let page, page != scrolledPage, page != target else { return }
                scroll(to: page, router: router)
            }
            .onChange(of: scrolledPage) { _, page in
                // Au doigt seulement : un défilement lancé par le code se règle à son arrivée.
                guard target == nil, let page, page != router.page else { return }
                router.page = page
            }
        }
    }

    /// Défile par la liaison de `scrollPosition`, seule à garder `scrolledPage` juste.
    private func scroll(to page: Page, router: AppRouter) {
        let plan = PageMotion.plan(from: scrolledPage ?? .home, to: page, reduceMotion: reduceMotion)
        arrival?.cancel()
        if let jump = plan.jump {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { scrolledPage = jump }
        }
        guard plan.slides else {
            target = nil
            return
        }
        target = page
        arrival = Task {
            // La voisine posée sans animation doit être affichée avant de glisser, sinon les deux changements
            // se fondent en un seul défilement à travers toutes les pages.
            if plan.jump != nil {
                guard (try? await Task.sleep(for: .milliseconds(30))) != nil else { return }
            }
            withAnimation(.smooth(duration: PageMotion.duration)) { scrolledPage = page }
            guard (try? await Task.sleep(for: .seconds(PageMotion.duration + 0.1))) != nil else { return }
            target = nil
            // Défilement repris au doigt en route : la page est celle où il s'est arrêté.
            if let scrolledPage, scrolledPage != router.page { router.page = scrolledPage }
        }
    }
}

/// Diffère les gestes système du bord bas tant que le glissement peut ouvrir le dock : le premier glissement revient
/// à Totem, le Dock d'iPadOS demande un second glissement. Dock déjà montré, épinglé, interdit (Invité, Bonne nuit) ou
/// couvert : le geste système reste direct. Un modificateur à part, pour que l'apparition du dock ne recalcule que
/// lui et pas toute la vue des pages.
private struct DockEdgeDeferral: ViewModifier {
    let dock: DockController
    let canSwipe: Bool

    func body(content: Content) -> some View {
        content.defersSystemGestures(on: canSwipe && !dock.isRevealed ? .bottom : [])
    }
}

/// Mise en page commune des pages autres que l'accueil : titre à gauche, actions de la page à droite.
struct PageScaffold<Trailing: View, Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    var mode: ServiceMode?
    /// Contexte de la page (lieu de la météo), en gris à côté du titre.
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.section) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(TotemFont.pageTitle)
                    .foregroundStyle(theme.colors.text)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if let mode { DemoBadgeIfNeeded(mode: mode) }
                Spacer()
                trailing
            }
            .frame(height: 60)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .pageInsets(theme)
    }
}

extension PageScaffold where Trailing == EmptyView {
    init(title: String, mode: ServiceMode? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.mode = mode
        trailing = EmptyView()
        self.content = content()
    }
}
