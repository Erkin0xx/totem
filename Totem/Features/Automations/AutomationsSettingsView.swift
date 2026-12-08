import SwiftUI

/// Réglages des automatisations : état actuel, chaque règle et le journal des dernières actions.
struct AutomationsSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = services.settings
        let format = FrenchFormat(time: services.environment.time)
        Form {
            AutomationStatusSection(format: format)
            morningSection(settings: $settings.value.automations)
            brightnessSection(settings: $settings.value.automations)
            presenceSection(settings: $settings.value.automations)
            arrivalSection(settings: $settings.value.automations)
            batterySection(settings: $settings.value.automations)
            AutomationDemoSection()
            AutomationJournalSection(format: format)
        }
    }

    // MARK: Lumière du matin

    private func morningSection(settings: Binding<AutomationSettings>) -> some View {
        Section {
            Toggle("Allumer une pièce les jours au bureau", isOn: settings.morningLightEnabled)
                .frame(minHeight: theme.space.minTouch)
            Picker("Pièce", selection: settings.morningRoomId) {
                Text("Aucune").tag(String?.none)
                ForEach(services.hue.rooms) { room in
                    Text(room.name).tag(String?.some(room.id))
                }
            }
            .frame(minHeight: theme.space.minTouch)
            WallClockPicker(title: "Allumage", value: settings.morningOn)
            WallClockPicker(title: "Extinction", value: settings.morningOff)
            if settings.wrappedValue.morningOff.minutesSinceMidnight <= settings.wrappedValue.morningOn.minutesSinceMidnight {
                Text("L'extinction doit suivre l'allumage.")
                    .foregroundStyle(theme.colors.warning)
            }
        } header: {
            Text("Lumière du matin")
        } footer: {
            Text("Du lundi au vendredi, sauf jour férié et statut RTT, CP, JTT ou Limoges trouvé dans l'agenda. Sans accès à l'agenda, Totem ne peut pas voir un congé : la pièce ne s'allume pas.")
        }
    }

    // MARK: Écran

    private func brightnessSection(settings: Binding<AutomationSettings>) -> some View {
        Section {
            Toggle("Suivre le soleil", isOn: settings.screenBrightnessEnabled)
                .frame(minHeight: theme.space.minTouch)
            PercentSlider(title: "Le jour", value: settings.dayBrightness)
            PercentSlider(title: "La nuit", value: settings.nightBrightness)
            Stepper(value: settings.brightnessTransitionMinutes, in: 0...180, step: 15) {
                LabeledContent("Fondu", value: "\(settings.wrappedValue.brightnessTransitionMinutes) min")
            }
            .frame(minHeight: theme.space.minTouch)
        } header: {
            Text("Luminosité de l'écran")
        } footer: {
            Text("Le fondu est centré sur le lever et sur le coucher du soleil. Un réglage fait à la main tient jusqu'au prochain changement de la courbe.")
        }
    }

    // MARK: Départ

    private func presenceSection(settings: Binding<AutomationSettings>) -> some View {
        Section {
            Toggle("Écran noir quand la maison est vide", isOn: settings.absenceBlackoutEnabled)
                .frame(minHeight: theme.space.minTouch)
            Stepper(value: settings.blackoutRelockMinutes, in: 1...30) {
                LabeledContent("Après un toucher, noir de nouveau", value: "\(settings.wrappedValue.blackoutRelockMinutes) min")
            }
            .frame(minHeight: theme.space.minTouch)
            Toggle("Tout éteindre au départ", isOn: settings.departureLightsOff)
                .frame(minHeight: theme.space.minTouch)
            Toggle("Mettre la musique en pause", isOn: settings.departurePausesMusic)
                .frame(minHeight: theme.space.minTouch)
            Toggle("Prévenir des lampes oubliées", isOn: settings.forgottenLightsEnabled)
                .frame(minHeight: theme.space.minTouch)
            Stepper(value: settings.forgottenLightsDelayMinutes, in: 1...30) {
                LabeledContent("Vérification après", value: "\(settings.wrappedValue.forgottenLightsDelayMinutes) min")
            }
            .frame(minHeight: theme.space.minTouch)
            Toggle("Pense-bête au départ du matin", isOn: settings.morningReminderEnabled)
                .frame(minHeight: theme.space.minTouch)
            WallClockPicker(title: "Matin à partir de", value: settings.morningReminderStart)
            WallClockPicker(title: "Jusqu'à", value: settings.morningReminderEnd)
            Stepper(value: settings.rainThresholdPercent, in: 10...90, step: 10) {
                LabeledContent("Parapluie dès", value: format.percent(Double(settings.wrappedValue.rainThresholdPercent)))
            }
            .frame(minHeight: theme.space.minTouch)
        } header: {
            Text("Départ et absence")
        } footer: {
            Text("Au départ, la prise du chargeur reste allumée. Les lampes oubliées et le pense-bête (parapluie, messages du jour) partent sur l'iPhone (PWA ou ntfy) ; le bouton « Éteindre » ouvre le raccourci « Totem Éteindre ».")
        }
    }

    private var format: FrenchFormat { FrenchFormat(time: services.environment.time) }

    // MARK: Arrivée

    private func arrivalSection(settings: Binding<AutomationSettings>) -> some View {
        let rooms = services.hue.rooms
        let chosen = ArrivalDepartureRules.arrivalRooms(settings: settings.wrappedValue, rooms: rooms).map(\.id)
        return Section {
            Toggle("Allumer en arrivant si le soleil est couché", isOn: settings.arrivalLightsEnabled)
                .frame(minHeight: theme.space.minTouch)
            Toggle("Retrouver l'ambiance du départ", isOn: settings.arrivalRestoresAmbiance)
                .frame(minHeight: theme.space.minTouch)
            Stepper(value: settings.arrivalDarkMarginMinutes, in: 0...90, step: 15) {
                LabeledContent("Dès avant le coucher", value: "\(settings.wrappedValue.arrivalDarkMarginMinutes) min")
            }
            .frame(minHeight: theme.space.minTouch)
            ForEach(rooms) { room in
                Toggle(room.name, isOn: Binding(
                    get: { chosen.contains(room.id) },
                    set: { on in
                        var ids = chosen
                        if on { ids.append(room.id) } else { ids.removeAll { $0 == room.id } }
                        settings.wrappedValue.arrivalRoomIds = rooms.map(\.id).filter(ids.contains)
                    }
                ))
                .frame(minHeight: theme.space.minTouch)
            }
        } header: {
            Text("Arrivée")
        } footer: {
            Text("Pièces allumées à l'arrivée. Sans choix, Salon et Entrée. L'écran se rallume et un résumé s'affiche ici.")
        }
    }

    // MARK: Batterie

    private func batterySection(settings: Binding<AutomationSettings>) -> some View {
        let value = settings.wrappedValue
        let plugName = services.settings.value.hue.chargerPlugId.flatMap { services.hue.light($0)?.name }
        let hasPlug = services.hue.chargerPlugId != nil
        return Section {
            Toggle("Gérer la charge par la prise Hue", isOn: Binding(
                get: { hasPlug && value.batteryManagementEnabled },
                set: { settings.wrappedValue.batteryManagementEnabled = $0 }
            ))
            .disabled(!hasPlug)
            .frame(minHeight: theme.space.minTouch)
            if !hasPlug {
                Text("Choisis d'abord la prise du chargeur dans Pièces et scènes : sans elle, Totem ne peut pas couper ni rebrancher l'iPad.")
                    .foregroundStyle(theme.colors.warning)
            }
            Stepper(value: settings.chargeStopPercent, in: AutomationSettings.chargeStopRange,
                    step: AutomationSettings.chargePercentStep) {
                LabeledContent("Couper à", value: format.percent(Double(value.chargeStopPercent)))
            }
            .frame(minHeight: theme.space.minTouch)
            Stepper(value: Binding(
                get: { value.chargeStartPercent },
                set: { settings.wrappedValue.chargeStartPercent = min($0, value.chargeStopPercent - AutomationSettings.minimumChargeGap) }
            ), in: AutomationSettings.chargeStartRange, step: AutomationSettings.chargePercentStep) {
                LabeledContent("Rebrancher à", value: format.percent(Double(value.chargeStartPercent)))
            }
            .frame(minHeight: theme.space.minTouch)
            LabeledContent("Prise", value: plugName ?? "Aucune, à choisir dans Pièces et scènes")
                .frame(minHeight: theme.space.minTouch)
        } header: {
            Text("Batterie de l'iPad")
        } footer: {
            Text("La prise est commandée seule, jamais avec sa pièce. iOS donne la batterie par pas de 5 % ; si la prise ne répond pas ou si l'iPad ne suit pas, une alerte part sur l'iPhone.")
        }
    }
}

/// État actuel lisible : aujourd'hui, prochaine action, soleil, écran, batterie.
private struct AutomationStatusSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let format: FrenchFormat

    var body: some View {
        let engine = services.automationEngine
        let settings = services.settings.value.automations
        let now = services.environment.clock.now
        let hue = services.hue
        let device = services.device
        Section {
            if let engine {
                LabeledContent("Aujourd'hui", value: engine.outlook?.verdict(for: now, time: format.time)?.label ?? "Calcul en cours")
                LabeledContent("Prochaine action", value: AutomationStatusText.nextMorningAction(
                    now: now, settings: settings, outlook: engine.outlook, state: engine.state.morning,
                    roomName: { hue.room($0)?.name }, format: format))
                LabeledContent("Lever et coucher", value: AutomationStatusText.sun(engine.sun, format: format))
                LabeledContent("Écran", value: screenText(engine: engine, now: now))
                LabeledContent("Batterie", value: AutomationStatusText.battery(level: device.batteryLevel, state: device.batteryState))
                LabeledContent("Prise du chargeur", value: AutomationStatusText.plug(
                    engine.plugStatus, name: hue.chargerPlugId.flatMap { hue.light($0)?.name }))
                if let alert = engine.state.charge.lastAlert {
                    Label(alert.label, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(theme.colors.warning)
                }
                LabeledContent("Présence", value: services.supabase.presence.state.label)
                if let summary = engine.arrivalSummary {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Arrivée de \(format.clock(summary.at))")
                            .font(TotemFont.bodyBold)
                        ForEach(summary.lines, id: \.self) { Text($0) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text("Le moteur des automatisations n'est pas démarré.")
                    .foregroundStyle(theme.colors.textMuted)
            }
        } header: {
            Text("État")
        }
    }

    private func screenText(engine: AutomationEngine, now: Date) -> String {
        if services.router.isBlackout { return "Noir, maison vide" }
        if engine.screenOwnedByMode { return "Laissé au mode en cours" }
        guard let target = engine.brightnessTarget(at: now) else { return "Réglage manuel" }
        return "Courbe à \(format.percent(target * 100))"
    }
}

/// Démo : simuler une arrivée ou un départ, et vérifier les lampes oubliées sans attendre.
private struct AutomationDemoSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        if let presence = services.supabase.presence as? any PresenceSimulating {
            Section {
                Button("Simuler une arrivée") { Task { await presence.simulate(.arrive) } }
                    .frame(minHeight: theme.space.minTouch)
                Button("Simuler un départ") { Task { await presence.simulate(.leave) } }
                    .frame(minHeight: theme.space.minTouch)
                if let engine = services.automationEngine {
                    Button("Vérifier les lampes oubliées maintenant") { Task { await engine.checkForgottenLightsNow() } }
                        .frame(minHeight: theme.space.minTouch)
                        .disabled(services.supabase.presence.state != .absent)
                    Button("Évaluer les règles maintenant") { engine.wake() }
                        .frame(minHeight: theme.space.minTouch)
                }
            } header: {
                Text("Démo")
            } footer: {
                Text("Les réactions apparaissent dans le journal ; les notifications de démo restent dans Totem. La batterie de démo gagne ou perd 1 % toutes les 15 secondes selon la prise.")
            }
        }
    }
}

private struct AutomationJournalSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let format: FrenchFormat

    var body: some View {
        let entries = services.automationEngine?.journal.entries ?? []
        let now = services.environment.clock.now
        Section("Dernières actions") {
            if entries.isEmpty {
                Text("Aucune action pour l'instant.").foregroundStyle(theme.colors.textMuted)
            }
            ForEach(entries.prefix(15)) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: entry.isFailure ? "exclamationmark.triangle" : entry.rule.systemImage)
                        .foregroundStyle(entry.isFailure ? theme.colors.warning : theme.colors.textMuted)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.text)
                        Text("\(entry.rule.label) · \(format.relativeDay(entry.date, now: now)) \(format.clock(entry.date))")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Heure murale (heure et minute) choisie dans le fuseau de la maison.
private struct WallClockPicker: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let title: String
    @Binding var value: WallClock

    var body: some View {
        let time = services.environment.time
        // Jour de référence fixe sans changement d'heure : l'heure choisie existe toujours.
        let reference = time.startOfDay(Date(timeIntervalSinceReferenceDate: 0))
        DatePicker(title, selection: Binding(
            get: { time.date(on: reference, at: value) },
            set: { value = time.wallClock(of: $0) }
        ), displayedComponents: .hourAndMinute)
        .environment(\.timeZone, time.timeZone)
        .environment(\.locale, Locale(identifier: "fr_FR"))
        .frame(minHeight: theme.space.minTouch)
    }
}

private struct PercentSlider: View {
    @Environment(\.theme) private var theme
    let title: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: FrenchFormat.paris.percent(value * 100))
            TotemSlider(value: $value, range: 0.05...1, accessibilityLabel: title)
        }
        .frame(minHeight: theme.space.minTouch)
    }
}
