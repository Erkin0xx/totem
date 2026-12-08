import SwiftUI

/// Affichage de Totem sur la télé (écran externe par la recopie AirPlay), dans Réglages, Musique et télé.
struct TVSettingsSection: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        let display = services.externalDisplay
        Section {
            Toggle("Afficher Totem sur la télé", isOn: $settings.value.tv.isEnabled)
            LabeledContent("Écran externe", value: display.connectedSize.map { "Relié, \(Int($0.width)) x \(Int($0.height)) pt" } ?? "Aucun")
            if display.isConnected {
                TimelineView(.everyMinute) { context in
                    LabeledContent("En ce moment", value: services.tvContent(at: context.date).label)
                }
            }
        } header: {
            Text("Télé")
        } footer: {
            Text("Recopie vers l'Apple TV depuis le centre de contrôle : Totem y montre sa propre vue, rien de personnel.")
        }
    }
}
