import SwiftUI

/// Pages balayées à l'horizontale, façon CarPlay.
struct PagerView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var router = services.router
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Page.allCases) { page in
                        pageView(page)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(page)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $router.page)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            // `scrollPosition` seul n'applique pas toujours une page posée par le code (au lancement,
            // ou par un mode déclenché à distance) : on force le défilement.
            .onAppear { proxy.scrollTo(router.page ?? .home) }
            .onChange(of: router.page) { _, page in
                if let page { proxy.scrollTo(page) }
            }
        }
        .overlay(alignment: .topTrailing) {
            PageChrome()
                .padding(.top, 16)
                .padding(.trailing, PageChrome.trailingInset)
        }
        .overlay(alignment: .bottom) {
            PageIndicator(current: router.page ?? .home) { router.page = $0 }
                .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func pageView(_ page: Page) -> some View {
        switch page {
        case .home: HomePage()
        case .plan: PlanPage()
        case .music: MusicPage()
        case .recipes: RecipesPage()
        case .weather: WeatherPage()
        case .sport: SportPage()
        case .trips: TripsPage()
        case .life: LifePage()
        }
    }
}

/// Modes de la soirée, accès au profil (QR du Wi-Fi) et Réglages, visibles sur chaque page.
struct PageChrome: View {
    static let trailingInset: CGFloat = 16
    static let buttonCount: CGFloat = 3

    /// Largeur que l'en-tête d'une page laisse libre à droite pour que ses propres boutons ne passent pas sous ce chrome.
    static func reservedWidth(_ theme: Theme) -> CGFloat {
        buttonCount * theme.space.minTouch + trailingInset - theme.space.screen + 12
    }

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            Menu {
                Button("Bonne nuit", systemImage: "moon.zzz") { activate(.goodNight) }
                Button("Cheminée", systemImage: "flame") { services.router.present(.fireplace) }
                if services.environment.secrets.string(for: .guestExitCode) != nil {
                    Button("Mode Invité", systemImage: "person.2") { activate(.guest) }
                } else {
                    Button("Mode Invité : régler d'abord le code", systemImage: "person.2") {
                        services.router.present(.settings)
                    }
                }
            } label: {
                Image(systemName: "moon.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: 44, height: 44)
                    .background(theme.colors.surface, in: Circle())
                    .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Modes : Bonne nuit, Cheminée, Invité")
            RoundIconButton(systemImage: "qrcode", label: "QR code du Wi-Fi") {
                services.router.present(.wifiQR)
            }
            RoundIconButton(systemImage: "gearshape.fill", label: "Réglages") {
                services.router.present(.settings)
            }
        }
    }

    private func activate(_ mode: HouseMode) {
        Task {
            do {
                try await services.house.activateMode(mode)
            } catch {
                Log.app.error("Mode \(mode.rawValue, privacy: .public) refusé : \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

private struct PageIndicator: View {
    @Environment(\.theme) private var theme
    let current: Page
    let select: (Page) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Page.allCases) { page in
                Button {
                    select(page)
                } label: {
                    Capsule()
                        .fill(page == current ? theme.colors.text : theme.colors.surface3)
                        .frame(width: page == current ? 18 : 7, height: 7)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(page.title)
                .accessibilityAddTraits(page == current ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.15), value: current)
    }
}

/// Mise en page commune des pages autres que l'accueil : titre à gauche, place pour l'engrenage à droite.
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
                Color.clear.frame(width: PageChrome.reservedWidth(theme), height: 1)
            }
            .frame(height: 60)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.top, 16)
        .padding(.bottom, 36)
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
