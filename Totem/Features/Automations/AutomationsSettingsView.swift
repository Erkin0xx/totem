import SwiftUI

/// Réglages des automatisations : état actuel, chaque règle, Bonne nuit et la présence. La luminosité et l'écran noir
/// sont dans Écran et style, le journal et les essais dans Avancé.
struct AutomationsSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = services.settings
        let format = FrenchFormat(time: services.environment.time)
        Form {
            AutomationStatusSection(format: format)
            morningSection(settings: $settings.value.automations)
            departureSection(settings: $settings.value.automations)
            arrivalSection(settings: $settings.value.automations)
            GoodNightSettingsSection()
            batterySection(settings: $settings.value.automations)
            Section {
                SettingsLink(subpage: .presence, value: services.supabase.presence.state.label)
            }
        }
    }

    // MARK: Lumière du matin

    private func morningSection(settings: Binding<AutomationSettings>) -> some View {
        Section {
            Toggle("Allumer une pièce les jours au bureau", isOn: settings.morningLightEnabled)
            Picker("Pièce", selection: settings.morningRoomId) {
                Text("Aucune").tag(String?.none)
                ForEach(services.hue.rooms) { room in
                    Text(room.name).tag(String?.some(room.id))
                }
            }
            WallClockPicker(title: "Allumage", value: settings.morningOn)
            WallClockPicker(title: "Extinction", value: settings.morningOff)
            if settings.wrappedValue.morningOff.minutesSinceMidnight <= settings.wrappedValue.morningOn.minutesSinceMidnight {
                Text("L'extinction doit suivre l'allumage.")
                    .foregroundStyle(theme.colors.warning)
            }
        } header: {
            Text("Lumière du matin")
        } footer: {
            Text("Du lundi au vendredi, sauf jour férié ou congé posé dans l'agenda ; sans agenda, rien ne s'allume.")
        }
    }

    // MARK: Départ

    private func departureSection(settings: Binding<AutomationSettings>) -> some View {
        Section {
            Toggle("Tout éteindre au départ", isOn: settings.departureLightsOff)
            Toggle("Mettre la musique en pause", isOn: settings.departurePausesMusic)
            Toggle("Prévenir des lampes oubliées", isOn: settings.forgottenLightsEnabled)
            Stepper(value: settings.forgottenLightsDelayMinutes, in: 1...30) {
                LabeledContent("Vérification après", value: "\(settings.wrappedValue.forgottenLightsDelayMinutes) min")
            }
            Toggle("Pense-bête au départ du matin", isOn: settings.morningReminderEnabled)
            WallClockPicker(title: "Matin à partir de", value: settings.morningReminderStart)
            WallClockPicker(title: "Jusqu'à", value: settings.morningReminderEnd)
            Stepper(value: settings.rainThresholdPercent, in: 10...90, step: 10) {
                LabeledContent("Parapluie dès", value: format.percent(Double(settings.wrappedValue.rainThresholdPercent)))
            }
        } header: {
            Text("Départ")
        } footer: {
            Text("Lampes oubliées et pense-bête partent sur l'iPhone ; la prise du chargeur reste allumée.")
        }
    }

    private var format: FrenchFormat { FrenchFormat(time: services.environment.time) }

    // MARK: Arrivée

    private func arrivalSection(settings: Binding<AutomationSettings>) -> some View {
        let rooms = services.hue.rooms
        let chosen = ArrivalDepartureRules.arrivalRooms(settings: settings.wrappedValue, rooms: rooms).map(\.id)
        return Section {
            Toggle("Allumer en arrivant si le soleil est couché", isOn: settings.arrivalLightsEnabled)
            Toggle("Retrouver l'ambiance du départ", isOn: settings.arrivalRestoresAmbiance)
            Stepper(value: settings.arrivalDarkMarginMinutes, in: 0...90, step: 15) {
                LabeledContent("Dès avant le coucher", value: "\(settings.wrappedValue.arrivalDarkMarginMinutes) min")
            }
            ForEach(rooms) { room in
                Toggle(room.name, isOn: Binding(
                    get: { chosen.contains(room.id) },
                    set: { on in
                        var ids = chosen
                        if on { ids.append(room.id) } else { ids.removeAll { $0 == room.id } }
                        settings.wrappedValue.arrivalRoomIds = rooms.map(\.id).filter(ids.contains)
                    }
                ))
            }
        } header: {
            Text("Arrivée")
        } footer: {
            Text("Sans pièce choisie, Salon et Entrée s'allument.")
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
            if !hasPlug {
                Text("Choisis d'abord la prise du chargeur dans Lumières, Pièces et scènes.")
                    .foregroundStyle(theme.colors.warning)
            }
            Stepper(value: settings.chargeStopPercent, in: AutomationSettings.chargeStopRange,
                    step: AutomationSettings.chargePercentStep) {
                LabeledContent("Couper à", value: format.percent(Double(value.chargeStopPercent)))
            }
            Stepper(value: Binding(
                get: { value.chargeStartPercent },
                set: { settings.wrappedValue.chargeStartPercent = min($0, value.chargeStopPercent - AutomationSettings.minimumChargeGap) }
            ), in: AutomationSettings.chargeStartRange, step: AutomationSettings.chargePercentStep) {
                LabeledContent("Rebrancher à", value: format.percent(Double(value.chargeStartPercent)))
            }
            LabeledContent("Prise", value: plugName ?? "Aucune")
        } header: {
            Text("Batterie de l'iPad")
        } footer: {
            Text("Si la prise ne répond pas ou si l'iPad ne suit pas, une alerte part sur l'iPhone.")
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

/// Journal des dernières actions des automatisations (Réglages, Avancé).
struct AutomationJournalView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let entries = services.automationEngine?.journal.entries ?? []
        let now = services.environment.clock.now
        let format = FrenchFormat(time: services.environment.time)
        Form {
            Section("Dernières actions") {
                if entries.isEmpty {
                    Text("Aucune action pour l'instant.").foregroundStyle(theme.colors.textMuted)
                }
                ForEach(entries.prefix(30)) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: entry.isFailure ? "exclamationmark.triangle" : entry.rule.systemImage)
                            .foregroundStyle(entry.isFailure ? theme.colors.warning : theme.colors.textMuted)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.text)
                            Text("\(entry.rule.label) · \(format.relativeDay(entry.date, now: now)) \(format.clock(entry.date))")
                                .font(.footnote)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Bonne nuit : lampe de chevet gardée tamisée et fin automatique du mode le matin.
private struct GoodNightSettingsSection: View {
    @Environment(AppServices.self) private var services

    private static let wakeChoices: [WallClock] = stride(from: 5 * 60, through: 11 * 60, by: 30).map {
        WallClock(hour: $0 / 60, minute: $0 % 60)
    }

    var body: some View {
        @Bindable var settings = services.settings
        let lights = services.hue.lights.filter { $0.id != settings.value.hue.chargerPlugId }
        Section {
            Picker("Lampe de chevet", selection: $settings.value.screens.goodNightBedsideLightId) {
                Text("Aucune").tag(String?.none)
                ForEach(lights) { light in
                    Text(light.roomName.map { "\(light.name) (\($0))" } ?? light.name).tag(Optional(light.id))
                }
            }
            Picker("Fin automatique", selection: wakeBinding) {
                ForEach(Self.wakeChoices, id: \.minutesSinceMidnight) { wake in
                    Text("\(wake.hour):\(String(format: "%02d", wake.minute))").tag(wake.minutesSinceMidnight)
                }
            }
        } header: {
            Text("Bonne nuit")
        } footer: {
            Text("Tout s'éteint en fondu sauf le chevet, tamisé, et la prise du chargeur.")
        }
    }

    private var wakeBinding: Binding<Int> {
        Binding(
            get: { services.settings.value.screens.goodNightWakeTime.minutesSinceMidnight },
            set: { services.settings.value.screens.goodNightWakeTime = WallClock(hour: $0 / 60, minute: $0 % 60) }
        )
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
    }
}
