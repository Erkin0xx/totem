import SwiftUI

/// Réveils de demain (décision 026) : les alarmes « Totem » de l'iPhone, chacune cochable, pour le jour visé.
/// Enregistrer écrit le choix dans Supabase et prévient l'iPhone ; le raccourci règle ensuite les alarmes.
/// Écran plein écran en verre noir, deux cartes donc deux flous ; inaccessible en mode Invité (priorité).
struct WakeAlarmsScreen: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var snapshot: WakeAlarmsSnapshot?
    @State private var selection: Set<WallClock> = []
    @State private var feedback: String?
    @State private var isSaving = false

    private var controller: WakeAlarmsController { services.wakeAlarms }

    var body: some View {
        FullScreenScaffold {
            FullScreenHeader(title: "Réveils de demain") {
                // Ouvert depuis le menu lune de n'importe quelle page ou depuis les Réglages : il rend la page affichée.
                BackPill(title: BackPill.back) { services.router.dismiss(.wakeAlarms) }
            }
        } content: {
            if let snapshot {
                // Les deux cartes prennent la hauteur de la plus haute, sans remplir l'écran.
                HStack(alignment: .top, spacing: theme.space.gutter) {
                    alarmsCard(snapshot)
                        .frame(width: 600)
                    summaryCard(snapshot)
                        .frame(maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            let loaded = await controller.load()
            snapshot = loaded
            selection = loaded.choice.enabled
            feedback = loaded.loadError
        }
    }

    // MARK: Alarmes

    private func alarmsCard(_ snapshot: WakeAlarmsSnapshot) -> some View {
        let day = snapshot.defaultChoice.day
        let format = FrenchFormat(time: controller.time)
        return Card {
            VStack(alignment: .leading, spacing: theme.space.group) {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "calendar")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityHidden(true)
                    Text(format.longDate(day))
                        .font(TotemFont.title)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    DemoBadgeIfNeeded(mode: services.supabase.wakeAlarms.mode)
                }
                if let reason = WakeAlarmRules.reasonText(snapshot.defaultChoice, now: controller.now, time: controller.time) {
                    ReasonPill(text: reason)
                } else if let usual = usualText(snapshot) {
                    Text(usual)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
                if snapshot.defaultChoice.alarms.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: theme.space.grid), count: 3),
                              spacing: theme.space.grid) {
                        ForEach(snapshot.defaultChoice.alarms, id: \.self) { alarm in
                            AlarmTile(time: alarm, isOn: selection.contains(alarm)) { toggle(alarm) }
                        }
                    }
                }
                if !snapshot.calendarReadable {
                    Text("Agenda non relié : RTT et CP ne se voient pas.")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textTertiary)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: theme.space.grid) {
            Text("Aucune alarme déclarée")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
            Button {
                services.router.presentSettings(.wakeAlarms)
            } label: {
                Label("Déclarer les alarmes", systemImage: "gearshape")
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        }
    }

    /// « Habituel du mercredi : 7:30 » un jour ordinaire, rien sans réveil habituel.
    private func usualText(_ snapshot: WakeAlarmsSnapshot) -> String? {
        guard let usual = snapshot.defaultChoice.enabledSorted.first else { return nil }
        let weekday = controller.time.weekday(of: snapshot.defaultChoice.day).name.lowercased()
        return "Habituel du \(weekday) : \(WakeAlarmRules.timeText(usual))"
    }

    private func toggle(_ alarm: WallClock) {
        if selection.contains(alarm) {
            selection.remove(alarm)
        } else {
            selection.insert(alarm)
        }
        feedback = nil
    }

    // MARK: Résumé et enregistrement

    private func summaryCard(_ snapshot: WakeAlarmsSnapshot) -> some View {
        let shown = WakeAlarmChoice(day: snapshot.defaultChoice.day, alarms: snapshot.defaultChoice.alarms,
                                    enabled: selection, isDefault: false, reason: nil)
        let stored = snapshot.stored.flatMap { $0.day == snapshot.defaultChoice.day ? $0 : nil }
        let isSaved = stored?.enabled == selection
        return Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                Image(systemName: selection.isEmpty ? "alarm" : "alarm.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityHidden(true)
                Text(WakeAlarmRules.summary(shown))
                    .font(TotemFont.value)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                Text(isSaved ? "Enregistré pour l'iPhone"
                     : selection == snapshot.defaultChoice.enabled ? "Proposé par défaut" : "Pas encore enregistré")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textTertiary)
                Spacer(minLength: 0)
                if let message = feedback ?? writeBlockedReason {
                    Text(message)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    selection = snapshot.defaultChoice.enabled
                    feedback = nil
                } label: {
                    Text("Par défaut")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
                .disabled(selection == snapshot.defaultChoice.enabled)
                .accessibilityHint("Revient au choix proposé pour ce jour")
                Button {
                    Task { await save(snapshot) }
                } label: {
                    Text(isSaving ? "Envoi…" : "Enregistrer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                .disabled(isSaving || snapshot.defaultChoice.alarms.isEmpty || !services.supabase.wakeAlarms.canWrite)
                .accessibilityHint("Enregistre le choix et prévient l'iPhone")
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    /// Pourquoi « Enregistrer » est grisé en mode réel : sans cette ligne, un compte absent de `members`
    /// ne voit qu'un bouton inerte.
    private var writeBlockedReason: String? {
        let service = services.supabase.wakeAlarms
        guard service.mode == .live, !service.canWrite else { return nil }
        return service.health.message ?? "Ce compte ne peut pas enregistrer. Ajoute-le aux membres de la maison dans Supabase."
    }

    private func save(_ current: WakeAlarmsSnapshot) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            feedback = try await controller.save(selection, snapshot: current)
            let saved = WakeAlarmRules.savedChoice(selection, defaultChoice: current.defaultChoice)
            var updated = current
            updated.choice = saved
            updated.stored = saved
            snapshot = updated
        } catch {
            feedback = error.localizedDescription
        }
    }
}

/// Raison d'un jour sans réveil : pastille neutre, picto du lit et « Demain : RTT ».
private struct ReasonPill: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        HStack(spacing: theme.space.iconGap) {
            Image(systemName: "bed.double.fill")
                .font(.system(size: 17, weight: .semibold))
                .accessibilityHidden(true)
            Text(text)
                .font(TotemFont.bodyStrong)
                .lineLimit(1)
        }
        .foregroundStyle(theme.colors.text)
        .padding(.horizontal, theme.space.cardPaddingCompact)
        .frame(height: 44)
        .background(theme.materials.control, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Une alarme : case ronde et heure en grand. Cochée, la tuile s'éclaircit ; la pression change le remplissage,
/// sans échelle ni animation.
private struct AlarmTile: View {
    @Environment(\.theme) private var theme
    let time: WallClock
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: theme.space.grid) {
                CheckCircle(isOn: isOn)
                Text(WakeAlarmRules.timeText(time))
                    .font(TotemFont.value)
                    .foregroundStyle(isOn ? theme.colors.text : theme.colors.textMuted)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, theme.space.cardPaddingCompact)
            .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(AlarmTileStyle(isOn: isOn))
        .accessibilityLabel("Alarme \(WakeAlarmRules.label(time))")
        .accessibilityValue(isOn ? "Activée" : "Coupée")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct AlarmTileStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
        configuration.label
            .background(configuration.isPressed ? theme.materials.controlPressed
                        : isOn ? theme.materials.control : theme.colors.tileOff, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(isOn ? 0.30 : 0.06), lineWidth: 1))
            .contentShape(shape)
    }
}
