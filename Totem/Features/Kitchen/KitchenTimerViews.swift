import SwiftUI

/// Un minuteur en cours : nom, décompte, pause ou reprise, +1 min, arrêt.
struct KitchenTimerChip: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let timer: KitchenTimer
    let now: Date

    var body: some View {
        let center = services.kitchenTimers!
        let isRinging = center.isRinging(timer.id)
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(timer.name)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(isRinging ? theme.colors.primaryText : theme.colors.text)
                    .lineLimit(1)
                Text(isRinging ? "C'est prêt" : KitchenFormat.countdown(timer.remaining(at: now)))
                    .font(TotemFont.pillValue)
                    .foregroundStyle(isRinging ? theme.colors.primaryText : (timer.isPaused ? theme.colors.textMuted : theme.colors.text))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(minWidth: 96, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityText(isRinging: isRinging))
            Spacer(minLength: 4)
            if isRinging {
                chipButton("plus", label: "Ajouter une minute à \(timer.name)") { center.extend(timer.id, by: 60) }
                chipButton("stop.fill", label: "Arrêter \(timer.name)") { center.stop(timer.id) }
            } else {
                chipButton(timer.isPaused ? "play.fill" : "pause.fill",
                           label: timer.isPaused ? "Reprendre \(timer.name)" : "Mettre \(timer.name) en pause") {
                    timer.isPaused ? center.resume(timer.id) : center.pause(timer.id)
                }
                chipButton("xmark", label: "Annuler \(timer.name)") { center.stop(timer.id) }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 76)
        .background(isRinging ? theme.colors.warning : theme.colors.surface2, in: .rect(cornerRadius: theme.shape.controlRadius))
    }

    private func chipButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.colors.text)
                .frame(width: 44, height: 44)
                .background(theme.colors.surface3, in: Circle())
                .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func accessibilityText(isRinging: Bool) -> String {
        if isRinging { return "\(timer.name), terminé" }
        let remaining = KitchenFormat.countdown(timer.remaining(at: now))
        return timer.isPaused ? "\(timer.name), en pause, reste \(remaining)" : "\(timer.name), reste \(remaining)"
    }
}

/// Rafraîchit les minuteurs à la seconde, seulement s'il y en a (A10 : pas de réveil inutile).
struct KitchenTimersTimeline<Content: View>: View {
    @Environment(AppServices.self) private var services
    @ViewBuilder var content: (_ timers: [KitchenTimer], _ now: Date) -> Content

    var body: some View {
        let timers = services.kitchenTimers.timers
        if timers.isEmpty {
            content([], services.environment.clock.now)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                content(timers, services.environment.clock.now)
            }
        }
    }
}

/// Boutons des préréglages : un toucher lance le minuteur.
struct TimerPresetButtons: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    var columns = 2

    var body: some View {
        let presets = services.settings.value.kitchen.timerPresets
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            ForEach(presets) { preset in
                Button {
                    services.kitchenTimers.start(preset)
                } label: {
                    VStack(spacing: 2) {
                        // Deux boutons par rangée dans une carte de 270 pt : un nom trop long (« Œufs mollets »)
                        // passe à la taille de légende plutôt que d'être réduit à une taille hors de l'échelle.
                        ViewThatFits(in: .horizontal) {
                            Text(preset.name)
                            Text(preset.name).font(TotemFont.caption)
                            Text(preset.name).font(TotemFont.caption).minimumScaleFactor(0.8)
                        }
                        .lineLimit(1)
                        Text(KitchenFormat.duration(preset.duration))
                            .font(TotemFont.caption.monospacedDigit())
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
                .accessibilityLabel("Lancer le minuteur \(preset.name), \(KitchenFormat.duration(preset.duration))")
            }
        }
    }
}

/// Carte « Minuteurs » de la page Recettes.
struct KitchenTimersCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var isEditingPresets = false

    var body: some View {
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                SectionTitle(title: "Minuteurs") {
                    Button("Modifier") { isEditingPresets = true }
                        .font(TotemFont.bodyBold)
                        .foregroundStyle(theme.colors.accent)
                        .frame(minWidth: 60, minHeight: 44)
                        .contentShape(Rectangle())
                        .padding(.vertical, -8)
                        .accessibilityLabel("Modifier les préréglages des minuteurs")
                }
                KitchenTimersTimeline { timers, now in
                    VStack(spacing: theme.space.iconGap) {
                        ForEach(timers) { timer in
                            KitchenTimerChip(timer: timer, now: now)
                        }
                    }
                }
                TimerPresetButtons()
            }
        }
        .sheet(isPresented: $isEditingPresets) {
            TimerPresetsEditor()
                .environment(services)
                .environment(\.theme, theme)
        }
        .onHomeReturnOrCover { isEditingPresets = false }
    }
}

/// Préréglages modifiables (`settings.value.kitchen.timerPresets`), en feuille depuis la carte des minuteurs.
struct TimerPresetsEditor: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TimerPresetsForm()
                .navigationTitle("Préréglages des minuteurs")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { EditButton() }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Terminé") { dismiss() }
                    }
                }
        }
        // Hors des Réglages : mêmes lignes de 60 pt que dans leur pile.
        .environment(\.defaultMinListRowHeight, theme.space.minTouch)
    }
}

/// Liste des préréglages, partagée par la feuille de la carte et par Réglages, Vie pratique.
struct TimerPresetsForm: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                ForEach($settings.value.kitchen.timerPresets) { $preset in
                    HStack(spacing: 16) {
                        TextField("Nom", text: $preset.name)
                        Stepper(value: Binding(
                            get: { min(240, max(1, Int(exactly: (preset.duration / 60).rounded()) ?? 1)) },
                            set: { preset.duration = TimeInterval($0 * 60) }
                        ), in: 1...240) {
                            Text(KitchenFormat.duration(preset.duration))
                                .monospacedDigit()
                                .frame(minWidth: 80, alignment: .trailing)
                        }
                        .frame(width: 240)
                    }
                }
                .onDelete { settings.value.kitchen.timerPresets.remove(atOffsets: $0) }
                .onMove { settings.value.kitchen.timerPresets.move(fromOffsets: $0, toOffset: $1) }
                Button("Ajouter un préréglage") {
                    settings.value.kitchen.timerPresets.append(TimerPreset(name: "Nouveau", duration: 10 * 60))
                }
            } header: {
                Text("Préréglages")
            } footer: {
                Text("De 1 minute à 4 heures. Balayer vers la gauche pour supprimer.")
            }
            Section {
                Button("Revenir aux préréglages d'origine") {
                    settings.value.kitchen.timerPresets = KitchenSettings.defaultPresets
                }
            }
        }
    }
}
