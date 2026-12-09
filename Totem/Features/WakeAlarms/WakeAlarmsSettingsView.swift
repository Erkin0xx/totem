import SwiftUI

/// Réglages, iPhone, Réveils : les alarmes « Totem » créées dans l'app Horloge de l'iPhone, et le réveil habituel de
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
                Text("Crée une fois dans l'app Horloge une alarme par heure, nommée comme ci-dessous ; le raccourci « Réveils de demain » allume celles cochées.")
                    .foregroundStyle(theme.colors.textMuted)
                if alarms.isEmpty, services.supabase.wakeAlarms.mode == .demo {
                    Text("Démo : sans alarme déclarée, l'écran des réveils montre des exemples.")
                        .foregroundStyle(theme.colors.textMuted)
                }
            } header: {
                Text("Mode d'emploi")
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
                }
                HStack {
                    DatePicker("Nouvelle alarme", selection: $newTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, time.timeZone)
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                    Button("Ajouter", action: add)
                        .disabled(!canAdd(alarms))
                }
            } header: {
                Text("Alarmes de l'iPhone")
            } footer: {
                Text(alarms.count >= WakeAlarmRules.maxAlarms
                     ? "\(WakeAlarmRules.maxAlarms) alarmes au plus."
                     : "Libellé à recopier tel quel dans Horloge : « Totem », une espace, puis l'heure.")
            }

            Section {
                ForEach(Weekday.allCases) { weekday in
                    Picker(weekday.name, selection: usualBinding(weekday)) {
                        Text("Aucun").tag(WallClock?.none)
                        ForEach(alarms, id: \.self) { alarm in
                            Text(WakeAlarmRules.timeText(alarm)).tag(WallClock?.some(alarm))
                        }
                    }
                }
            } header: {
                Text("Réveil habituel")
            } footer: {
                Text("Proposé chaque soir, sauf un jour de RTT, de CP, à Limoges ou férié.")
            }

            Section {
                Button("Ouvrir les réveils de demain") { services.router.present(.wakeAlarms) }
            } header: {
                Text("Demain")
            } footer: {
                Text("Aussi dans le menu lune. Le lien du raccourci se colle dans iPhone, Raccourcis.")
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
