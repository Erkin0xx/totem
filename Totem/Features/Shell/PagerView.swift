import SwiftUI

/// Pages balayées à l'horizontale sur toute la largeur, dock en bas par-dessus (décision 028).
///
/// Au doigt, la page suit puis se cale (défilement par pages). Un toucher dans le dock fait défiler jusqu'à la
/// page en ressort doux ; les pages traversées ne sont pas dessinées. Pendant tout mouvement, le verre des cartes
/// passe en aplat et revient à l'arrêt : sur l'A10, un flou recalculé à chaque image coûterait trop.
struct PagerView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var showsWifi = false
    @State private var dock = DockController()
    @State private var motion = PagerMotion()
    /// Page sous le défilement, suivie par `scrollPosition` ; `router.page` la suit au doigt.
    @State private var scrolledPage: Page? = .home
    /// Défilement lancé par le code (dock, mode, retour à l'accueil).
    @State private var transit: PageTransit?
    @State private var transitEnd: Task<Void, Never>?

    var body: some View {
        let router = services.router
        let isDockAllowed = DockRules.isAllowed(isGuestActive: services.modes.isActive(.guest),
                                                isGoodNightActive: services.modes.isActive(.goodNight))
        ZStack {
            pages(router: router)
                // Un toucher sur la page referme le dock, comme dans iPadOS ; le toucher agit quand même.
                .simultaneousGesture(TapGesture().onEnded { dock.hide() })
            DockOverlay(dock: dock, current: router.page ?? .home, pagesAreMoving: motion.isMoving || transit != nil,
                        select: { router.page = $0 }, showWifi: { showsWifi = true })
        }
        .ignoresSafeArea()
        .overlay {
            if showsWifi {
                WifiQRPopup { showsWifi = false }
            }
        }
        .onHomeReturnOrCover { showsWifi = false }
        .onAppear {
            if DebugLaunch.opensWifiQR { showsWifi = true }
            dock.revealsOnlyFromHandle = DebugLaunch.dock == .hidden
            dock.reveal()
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
                        Group {
                            if let transit, PageMotion.isSkipped(page, from: transit.from, to: transit.to) {
                                Color.clear
                            } else {
                                ThemedPage(page: page)
                            }
                        }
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
            .environment(\.flattensGlass, motion.isMoving || transit != nil)
            // `scrollPosition` seul n'applique pas toujours une page posée par le code (au lancement,
            // ou par un mode déclenché à distance) : on force le défilement.
            .onAppear {
                let page = router.page ?? .home
                proxy.scrollTo(page)
                scrolledPage = page
            }
            .onChange(of: router.page) { _, page in
                guard let page else { return }
                revealDockAfterPageChange(router: router)
                guard page != scrolledPage else { return }
                scroll(to: page, proxy: proxy, router: router)
            }
            .onChange(of: scrolledPage) { _, page in
                // Au doigt seulement : un défilement lancé par le code passe par les pages traversées.
                guard transit == nil, let page, page != router.page else { return }
                router.page = page
            }
        }
    }

    private func scroll(to page: Page, proxy: ScrollViewProxy, router: AppRouter) {
        let from = transit?.from ?? scrolledPage ?? .home
        switch PageMotion.style(from: from, to: page, reduceMotion: reduceMotion) {
        case .immediate:
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { proxy.scrollTo(page) }
        case .slide(let duration):
            transit = PageTransit(from: from, to: page)
            withAnimation(.smooth(duration: duration)) { proxy.scrollTo(page) }
            transitEnd?.cancel()
            transitEnd = Task {
                guard (try? await Task.sleep(for: .seconds(duration + 0.1))) != nil else { return }
                transit = nil
                // Défilement repris au doigt en route : la page est celle où il s'est arrêté.
                if let scrolledPage, scrolledPage != router.page { router.page = scrolledPage }
            }
        }
    }

    private func revealDockAfterPageChange(router: AppRouter) {
        let isAutomatic = DockRules.isAutomaticPageChange(lastActivity: router.lastActivity,
                                                          now: services.environment.clock.now)
        if DockRules.revealsOnPageChange(isAutomatic: isAutomatic, isAllowed: dock.isAllowed) {
            dock.reveal()
        }
    }
}

/// Défilement lancé par le code, d'une page à une autre.
private struct PageTransit: Equatable {
    var from: Page
    var to: Page
}

/// Mise en page commune des pages autres que l'accueil : titre à gauche, actions de la page à droite.
struct PageScaffold<Trailing: View, Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    var mode: ServiceMode?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.section) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(TotemFont.pageTitle)
                    .foregroundStyle(theme.colors.text)
                    .accessibilityAddTraits(.isHeader)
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
