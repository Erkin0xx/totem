import SwiftUI

private let partnerPalette = ["#FF9F0A", "#BF5AF2", "#FF375F", "#64D2FF", "#30D158", "#FFD60A"]
private let binPalette = ["#30D158", "#FFD60A", "#0A84FF", "#8E8E93", "#A2845E", "#FF9F0A"]

/// Accès à l'agenda et aux contacts, calendriers affichés, calendrier de sa copine et sa couleur.
struct CalendarSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let calendar = services.calendar
        let settings = services.settings.value.calendar
        Form {
            Section {
                LabeledContent("Agenda", value: label(calendar.authorization))
                if calendar.authorization == .notDetermined {
                    Button("Autoriser l'accès à l'agenda") {
                        Task { await services.calendar.requestAccess() }
                    }
                    .frame(minHeight: theme.space.minTouch)
                }
                LabeledContent("Contacts", value: services.contacts.health.message ?? "Relié")
                if case .notConfigured = services.contacts.health {
                    Button("Autoriser l'accès aux contacts") {
                        Task { await services.contacts.requestAccess() }
                    }
                    .frame(minHeight: theme.space.minTouch)
                }
            } header: {
                Text("Accès")
            } footer: {
                Text("Un accès refusé se rétablit dans Réglages de l'iPad, Totem. L'iPad doit être connecté au compte iCloud pour que les statuts apparaissent sur l'iPhone.")
            }

            if calendar.authorization == .fullAccess {
                Section {
                    ForEach(calendar.calendars) { info in
                        Toggle(isOn: visibility(info.id)) {
                            HStack(spacing: 10) {
                                Circle().fill(Color(hexString: info.colorHex) ?? .gray).frame(width: 12, height: 12)
                                Text(info.title)
                            }
                        }
                        .frame(minHeight: theme.space.minTouch)
                    }
                } header: {
                    Text("Calendriers affichés sur l'accueil")
                } footer: {
                    Text("Le calendrier de sa copine reste toujours affiché.")
                }

                Section("Calendrier de sa copine") {
                    Picker("Calendrier", selection: partnerBinding) {
                        Text("Aucun").tag(String?.none)
                        ForEach(calendar.calendars) { info in
                            Text(info.title).tag(String?.some(info.id))
                        }
                    }
                    .frame(minHeight: theme.space.minTouch)
                    HStack(spacing: 4) {
                        Text("Couleur")
                        Spacer()
                        ForEach(partnerPalette, id: \.self) { hex in
                            ColorSwatch(hex: hex, isActive: settings.partnerColorHex == hex) {
                                update { $0.partnerColorHex = hex }
                            }
                        }
                    }
                }

                Section {
                    LabeledContent("Calendrier", value: DayStatusRules.totemCalendarTitle)
                } header: {
                    Text("Statuts du jour")
                } footer: {
                    Text("RTT, CP, JTT et Limoges sont posés en événements « toute la journée » dans le calendrier « Totem », créé au premier statut. Ils sont lus dans tous les calendriers sauf celui de sa copine.")
                }
            }
        }
    }

    private func label(_ authorization: CalendarAuthorization) -> String {
        switch authorization {
        case .fullAccess: "Accès complet"
        case .notDetermined: "Pas encore demandé"
        case .writeOnly: "Écriture seule, insuffisant"
        case .denied: "Refusé"
        case .restricted: "Restreint"
        }
    }

    private func visibility(_ id: String) -> Binding<Bool> {
        Binding {
            let ids = services.settings.value.calendar.visibleCalendarIds
            return ids.isEmpty || ids.contains(id)
        } set: { isOn in
            let all = services.calendar.calendars.map(\.id)
            update { settings in
                var ids = Set(settings.visibleCalendarIds.isEmpty ? all : settings.visibleCalendarIds)
                if isOn { ids.insert(id) } else { ids.remove(id) }
                settings.visibleCalendarIds = Set(all).isSubset(of: ids) ? [] : all.filter(ids.contains)
            }
        }
    }

    private var partnerBinding: Binding<String?> {
        Binding {
            let stored = services.settings.value.calendar.partnerCalendarId
            return services.calendar.mode == .demo ? DemoCalendarService.effectivePartner(stored) : stored
        } set: { id in
            update { $0.partnerCalendarId = id }
        }
    }

    private func update(_ change: (inout CalendarSettings) -> Void) {
        change(&services.settings.value.calendar)
        Task { await services.calendar.refresh() }
    }
}

/// Bacs (jour, libellé, couleur) et heure du rappel de la veille.
struct BinsSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = services.settings
        let time = services.environment.time
        Form {
            Section {
                ForEach($settings.value.bins.rules) { $rule in
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Nom du bac", text: $rule.label)
                            .font(.headline)
                        Picker("Jour de collecte", selection: $rule.weekday) {
                            ForEach(Weekday.allCases) { day in
                                Text(day.name).tag(day)
                            }
                        }
                        HStack(spacing: 4) {
                            Text("Couleur")
                            Spacer()
                            ForEach(binPalette, id: \.self) { hex in
                                ColorSwatch(hex: hex, isActive: rule.colorHex == hex) { rule.colorHex = hex }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .onDelete { settings.value.bins.rules.remove(atOffsets: $0) }
                Button("Ajouter un bac") {
                    settings.value.bins.rules.append(BinRule(weekday: .monday, label: "Nouveau bac", colorHex: binPalette[2]))
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Bacs")
            } footer: {
                Text("Balayer un bac vers la gauche pour le supprimer.")
            }

            Section {
                DatePicker("Heure du rappel", selection: reminderBinding(time: time), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, time.timeZone)
                    .environment(\.locale, Locale(identifier: "fr_FR"))
                    .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Rappel")
            } footer: {
                Text("Le rappel s'affiche la veille de la collecte à partir de cette heure, jusqu'au jour même à midi, sauf si le bac est marqué « Fait ».")
            }
        }
    }

    private func reminderBinding(time: TimeContext) -> Binding<Date> {
        Binding {
            time.date(on: services.environment.clock.now, at: services.settings.value.bins.reminderTime)
        } set: { date in
            services.settings.value.bins.reminderTime = time.wallClock(of: date)
        }
    }
}
