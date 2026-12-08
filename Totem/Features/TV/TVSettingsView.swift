import SwiftUI

/// Réglage de l'affichage de Totem sur la télé (écran externe par la recopie AirPlay).
struct TVSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = services.settings
        let display = services.externalDisplay
        Form {
            Section {
                Toggle("Afficher Totem sur la télé", isOn: $settings.value.tv.isEnabled)
                    .frame(minHeight: theme.space.minTouch)
                LabeledContent("Écran externe", value: display.connectedSize.map { "Relié, \(Int($0.width)) x \(Int($0.height)) pt" } ?? "Aucun")
                    .frame(minHeight: theme.space.minTouch)
                if display.isConnected {
                    TimelineView(.everyMinute) { context in
                        LabeledContent("En ce moment", value: services.tvContent(at: context.date).label)
                    }
                    .frame(minHeight: theme.space.minTouch)
                }
            } footer: {
                Text("Lancer la recopie de l'écran vers l'Apple TV depuis le centre de contrôle de l'iPad. Totem y affiche sa propre vue, sans copier l'iPad : l'heure, la météo et l'ambiance du moment, le feu de bois quand la cheminée est allumée, l'étape en cours du mode cuisine avec les minuteurs, le score d'un match suivi en direct. Écran noir pendant Bonne nuit et quand la maison est vide ; rien de personnel en mode Invité. Coupé, la télé recopie l'iPad.")
            }
        }
    }
}
