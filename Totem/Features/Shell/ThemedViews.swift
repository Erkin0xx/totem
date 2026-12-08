import Combine
import SwiftUI

/// Point d'entrée d'une page : choisit la mise en page du thème actif.
/// Toutes les mises en page reçoivent les mêmes données (la page demandée et `AppServices` dans l'environnement) ;
/// services et modèles ne savent rien du thème. Ajouter un thème = un cas dans `ThemeLayout` et sa vue ici.
struct ThemedPage: View {
    @Environment(\.theme) private var theme
    let page: Page

    var body: some View {
        switch theme.layout {
        case .base: BaseLayout.Page(page: page)
        }
    }
}

/// Point d'entrée d'un écran dédié, sur le même principe que `ThemedPage`.
struct ThemedScreen: View {
    @Environment(\.theme) private var theme
    let screen: Screen

    var body: some View {
        switch theme.layout {
        case .base: BaseLayout.Screen(screen: screen)
        }
    }
}

/// Mise en page de base : les pages et écrans actuels, habillés par le thème (verre noir).
enum BaseLayout {
    struct Page: View {
        let page: Totem.Page

        var body: some View {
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

    struct Screen: View {
        let screen: Totem.Screen

        var body: some View {
            switch screen {
            case .settings: SettingsView()
            case .goodNight: GoodNightView()
            case .guest: GuestView()
            case .cooking(let id): CookingView(recipeId: id)
            case .energy: EnergyDetailView()
            case .shopping: ShoppingScreen()
            case .fireplace: FireplaceView()
            case .wakeAlarms: WakeAlarmsScreen()
            }
        }
    }
}

/// Applique le thème choisi à toute l'app. En verre Automatique, il bascule en aplat quand l'iPad le réclame :
/// « Réduire la transparence », économie d'énergie, surchauffe.
struct ThemeHost<Content: View>: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var thermalState = ProcessInfo.processInfo.thermalState
    @ViewBuilder var content: Content

    var body: some View {
        let device = GlassDeviceState(reduceTransparency: reduceTransparency, lowPowerMode: lowPowerMode,
                                      thermalState: thermalState)
        let theme = Theme.resolve(services.settings.value.style, device: device)
        content
            .environment(\.theme, theme)
            .preferredColorScheme(theme.colorScheme)
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                .receive(on: RunLoop.main)) { _ in
                thermalState = ProcessInfo.processInfo.thermalState
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name.NSProcessInfoPowerStateDidChange)
                .receive(on: RunLoop.main)) { _ in
                lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }
}
