import SwiftUI

/// Réglages du retour à l'accueil et de Bonne nuit.
struct ScreensSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    private static let homeReturnChoices = [0, 1, 2, 5, 10, 15, 30, 60]

    var body: some View {
        @Bindable var settings = services.settings
        let lights = services.hue.lights.filter { $0.id != settings.value.hue.chargerPlugId }
        Form {
            Section {
                Picker("Retour à l'accueil après", selection: $settings.value.screens.homeReturnAfterMinutes) {
                    ForEach(Self.homeReturnChoices, id: \.self) { minutes in
                        Text(minutes == 0 ? "Jamais" : "\(minutes) min").tag(minutes)
                    }
                }
                .frame(minHeight: 44)
            } header: {
                Text("Retour à l'accueil")
            } footer: {
                Text("Après ce délai sans toucher l'écran, Totem ferme les Réglages et les écrans ouverts et revient à l'accueil. Sauf en cuisine (recette ou mode cuisine), pendant un minuteur qui sonne, devant la cheminée, en mode Bonne nuit ou Invité.")
            }

            Section {
                Picker("Lampe de chevet", selection: $settings.value.screens.goodNightBedsideLightId) {
                    Text("Aucune").tag(String?.none)
                    ForEach(lights) { light in
                        Text(light.roomName.map { "\(light.name) (\($0))" } ?? light.name).tag(Optional(light.id))
                    }
                }
                .frame(minHeight: 44)
                Picker("Fin automatique", selection: wakeBinding) {
                    ForEach(Self.wakeChoices, id: \.minutesSinceMidnight) { wake in
                        Text(FrenchFormat(time: services.environment.time).wallClock(wake)).tag(wake.minutesSinceMidnight)
                    }
                }
                .frame(minHeight: 44)
            } header: {
                Text("Bonne nuit")
            } footer: {
                Text("Toutes les lampes s'éteignent en fondu sauf le chevet, tamisé, et la prise du chargeur de l'iPad. La musique se met en pause, puis l'écran s'assombrit ; un toucher le rallume un instant.")
            }
        }
    }

    private static let wakeChoices: [WallClock] = stride(from: 5 * 60, through: 11 * 60, by: 30).map {
        WallClock(hour: $0 / 60, minute: $0 % 60)
    }

    private var wakeBinding: Binding<Int> {
        Binding(
            get: { services.settings.value.screens.goodNightWakeTime.minutesSinceMidnight },
            set: { services.settings.value.screens.goodNightWakeTime = WallClock(hour: $0 / 60, minute: $0 % 60) }
        )
    }
}

private extension FrenchFormat {
    func wallClock(_ wall: WallClock) -> String {
        "\(wall.hour):\(String(format: "%02d", wall.minute))"
    }
}
