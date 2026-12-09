import SwiftUI

/// Réglages des ambiances : accueil selon le moment, cheminée, ciel du soir.
struct AmbianceSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = services.settings
        @Bindable var ambiance = services.ambiance
        let ambianceSettings = $settings.value.ambiance
        Form {
            Section {
                Toggle("Adapter l'accueil au moment de la journée", isOn: ambianceSettings.adaptiveHome)
                TimelineView(.everyMinute) { context in
                    LabeledContent("En ce moment", value: services.ambiance.moment(at: context.date).label)
                }
                Picker("Aperçu", selection: $ambiance.previewPeriod) {
                    Text("Moment réel").tag(DayPeriod?.none)
                    ForEach(DayPeriod.allCases) { period in
                        Text(period.label).tag(DayPeriod?.some(period))
                    }
                }
            } header: {
                Text("Accueil")
            } footer: {
                Text("Météo et agenda le matin, lumières et musique le soir. L'aperçu s'efface au prochain lancement.")
            }

            Section {
                Picker("Pièce", selection: ambianceSettings.fireplaceRoomId) {
                    Text("Salon, sinon la première pièce").tag(String?.none)
                    ForEach(services.hue.rooms) { room in
                        Text(room.name).tag(String?.some(room.id))
                    }
                }
                Stepper(value: ambianceSettings.fireplaceBrightness, in: AmbianceSettings.brightnessRange, step: 5) {
                    LabeledContent("Luminosité", value: FrenchFormat.paris.percent(Double(ambianceSettings.wrappedValue.fireplaceBrightness)))
                }
                Button("Allumer la cheminée") {
                    services.ambiance.fireplaceOpenedFromSettings = true
                    services.router.present(.fireplace)
                }
            } header: {
                Text("Cheminée")
            } footer: {
                Text("Effet Feu ou Bougie si la lampe le propose, sinon blanc très chaud. L'éclairage d'avant revient en sortant.")
            }

            Section {
                Toggle("Prévenir l'iPhone avant un coucher flamboyant", isOn: ambianceSettings.sunsetNotificationEnabled)
                if let sky = services.weather.snapshot?.sunsetSky {
                    LabeledContent("Prochain coucher",
                                   value: "\(FrenchFormat(time: services.environment.time).clock(sky.sunset)), \(sky.quality.label.lowercased()) (\(sky.score)/100)")
                }
            } header: {
                Text("Ciel du soir")
            } footer: {
                Text("La notification part une heure avant le coucher, une fois par jour.")
            }
        }
    }
}
