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
            case .standby: StandbyView()
            case .goodNight: GoodNightView()
            case .guest: GuestView()
            case .cooking(let id): CookingView(recipeId: id)
            case .wifiQR: WifiQRView()
            case .energy: EnergyDetailView()
            case .fireplace: FireplaceView()
            }
        }
    }
}
