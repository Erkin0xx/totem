import SwiftUI

/// Réglages, Réveils : les alarmes « Totem » créées dans l'app Horloge de l'iPhone, et le réveil habituel de
/// chaque jour de semaine, proposé par défaut (décision 026).
struct WakeAlarmsSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var newTime = Date()
    @State private var hasSuggestedTime = false

    private var settings: WakeAlarmSettings { services.settings.value.wakeAlarms }
    private var time: TimeContext { services.environment.time }

    var body: some View {
        let alarms = settings.alarms
        Form {
            Section {
                Text("Crée une fois dans l'app Horloge de l'iPhone une alarme par heure, nommée exactement comme ci-dessous. Le raccourci « Réveils de demain » active celles cochées sur Totem et coupe les autres alarmes « Totem » (guide des raccourcis, paragraphe 12).")
                    .foregroundStyle(theme.colors.textMuted)
                if alarms.isEmpty, services.supabase.wakeAlarms.mode == .demo {
                    Text("Démo : sans alarme déclarée, l'écran des réveils montre des alarmes d'exemple.")
                        .foregroundStyle(theme.colors.textMuted)
                }
            }

            Section {
                ForEach(alarms, id: \.self) { alarm in
                    HStack {
                        Text(WakeAlarmRules.label(alarm))
                            .font(TotemFont.bodyStrong)
                        Spacer()
                        Button(role: .destructive) {
                            services.settings.value.wakeAlarms.remove(alarm)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
                        .accessibilityLabel("Retirer \(WakeAlarmRules.label(alarm))")
                    }
                    .frame(minHeight: theme.space.minTouch)
                }
                HStack {
                    DatePicker("Nouvelle alarme", selection: $newTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, time.timeZone)
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                    Button("Ajouter", action: add)
                        .disabled(!canAdd(alarms))
                        .frame(minHeight: theme.space.minTouch)
                }
            } header: {
                Text("Alarmes de l'iPhone")
            } footer: {
                Text(alarms.count >= WakeAlarmRules.maxAlarms
                     ? "\(WakeAlarmRules.maxAlarms) alarmes au plus."
                     : "Libellé à recopier tel quel dans l'app Horloge : « Totem », une espace, puis l'heure.")
            }

            Section {
                ForEach(Weekday.allCases) { weekday in
                    Picker(weekday.name, selection: usualBinding(weekday)) {
                        Text("Aucun").tag(WallClock?.none)
                        ForEach(alarms, id: \.self) { alarm in
                            Text(WakeAlarmRules.timeText(alarm)).tag(WallClock?.some(alarm))
                        }
                    }
                    .frame(minHeight: theme.space.minTouch)
                }
            } header: {
                Text("Réveil habituel")
            } footer: {
                Text("Proposé par défaut chaque soir. Rien n'est proposé si le jour est en RTT, en CP, à Limoges ou férié ; tu peux toujours cocher à la main.")
            }

            Section {
                Button("Ouvrir les réveils de demain") { services.router.present(.wakeAlarms) }
                    .frame(minHeight: theme.space.minTouch)
            } footer: {
                Text("Aussi dans le menu lune de la barre de navigation. Le lien iCloud du raccourci se colle dans Réglages, Raccourcis iPhone.")
            }
        }
        .onAppear {
            guard !hasSuggestedTime else { return }
            hasSuggestedTime = true
            suggestNewTime()
        }
    }

    private func canAdd(_ alarms: [WallClock]) -> Bool {
        alarms.count < WakeAlarmRules.maxAlarms && !alarms.contains(time.wallClock(of: newTime))
    }

    private func add() {
        services.settings.value.wakeAlarms.add(time.wallClock(of: newTime))
        suggestNewTime()
    }

    private func suggestNewTime() {
        let suggested = WakeAlarmRules.suggestedNewAlarm(existing: settings.alarms)
        newTime = time.date(on: services.environment.clock.now, at: suggested)
    }

    private func usualBinding(_ weekday: Weekday) -> Binding<WallClock?> {
        Binding(
            get: { services.settings.value.wakeAlarms.usual(for: weekday) },
            set: { services.settings.value.wakeAlarms.setUsual($0, for: weekday) }
        )
    }
}
