import SwiftUI

/// Barre de navigation verticale à gauche, pages balayées à l'horizontale à sa droite, façon CarPlay.
/// Les pages défilent à côté de la barre, jamais dessous : son flou reste posé sur le fond immobile.
struct PagerView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var showsWifi = false

    var body: some View {
        @Bindable var router = services.router
        HStack(spacing: 0) {
            NavigationRail(current: router.page ?? .home, select: { router.page = $0 }, showWifi: { showsWifi = true })
                .padding(.leading, theme.space.screenWithRail)
                .padding(.vertical, theme.space.screenWithRail)
            pages(router: router)
        }
        .ignoresSafeArea()
        .overlay {
            if showsWifi {
                WifiQRPopup { showsWifi = false }
            }
        }
        .onHomeReturnOrCover { showsWifi = false }
        .onAppear { if DebugLaunch.opensWifiQR { showsWifi = true } }
    }

    private func pages(router: AppRouter) -> some View {
        @Bindable var router = router
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Page.allCases) { page in
                        ThemedPage(page: page)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(page)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $router.page)
            .scrollIndicators(.hidden)
            // `scrollPosition` seul n'applique pas toujours une page posée par le code (au lancement,
            // ou par un mode déclenché à distance) : on force le défilement.
            .onAppear { proxy.scrollTo(router.page ?? .home) }
            .onChange(of: router.page) { _, page in
                if let page { proxy.scrollTo(page) }
            }
        }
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
