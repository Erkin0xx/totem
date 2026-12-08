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
                    .frame(minHeight: theme.space.minTouch)
                TimelineView(.everyMinute) { context in
                    LabeledContent("En ce moment", value: services.ambiance.moment(at: context.date).label)
                }
                .frame(minHeight: theme.space.minTouch)
                Picker("Aperçu", selection: $ambiance.previewPeriod) {
                    Text("Moment réel").tag(DayPeriod?.none)
                    ForEach(DayPeriod.allCases) { period in
                        Text(period.label).tag(DayPeriod?.some(period))
                    }
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Accueil")
            } footer: {
                Text("Le matin met en avant la météo, l'agenda et le départ (pas de départ un jour de télétravail) ; le soir les lumières, la musique et le ciel ; la nuit ne garde que l'essentiel. Le soir commence 45 minutes avant le coucher du soleil, entre 16 h et 19 h. L'aperçu sert à essayer une mise en page et s'efface au prochain lancement.")
            }

            Section {
                Picker("Pièce", selection: ambianceSettings.fireplaceRoomId) {
                    Text("Salon, sinon la première pièce").tag(String?.none)
                    ForEach(services.hue.rooms) { room in
                        Text(room.name).tag(String?.some(room.id))
                    }
                }
                .frame(minHeight: theme.space.minTouch)
                Stepper(value: ambianceSettings.fireplaceBrightness, in: AmbianceSettings.brightnessRange, step: 5) {
                    LabeledContent("Luminosité", value: FrenchFormat.paris.percent(Double(ambianceSettings.wrappedValue.fireplaceBrightness)))
                }
                .frame(minHeight: theme.space.minTouch)
                Button("Allumer la cheminée") {
                    services.ambiance.fireplaceOpenedFromSettings = true
                    services.router.present(.fireplace)
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Cheminée")
            } footer: {
                Text("Les lampes qui proposent l'effet Feu ou Bougie l'utilisent ; les autres passent en blanc très chaud tamisé. La prise du chargeur n'est jamais touchée. En sortant, l'éclairage d'avant revient, sauf si un mode (Cinéma, Bonne nuit, Invité) ou un départ ont pris la main : seuls les effets sont alors coupés.")
            }

            Section {
                Toggle("Prévenir l'iPhone avant un coucher flamboyant", isOn: ambianceSettings.sunsetNotificationEnabled)
                    .frame(minHeight: theme.space.minTouch)
                if let sky = services.weather.snapshot?.sunsetSky {
                    LabeledContent("Prochain coucher",
                                   value: "\(FrenchFormat(time: services.environment.time).clock(sky.sunset)), \(sky.quality.label.lowercased()) (\(sky.score)/100)")
                        .frame(minHeight: theme.space.minTouch)
                }
            } header: {
                Text("Ciel du soir")
            } footer: {
                Text("Estimation d'après les nuages bas, moyens et hauts annoncés par Open-Meteo à l'heure du coucher : des nuages hauts épars au-dessus d'un horizon dégagé donnent les plus beaux ciels, des nuages bas l'éteignent. La notification part une heure avant, une fois par jour.")
            }
        }
    }
}
