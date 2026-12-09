import SwiftUI

private let partnerPalette = ["#FF9F0A", "#BF5AF2", "#FF375F", "#64D2FF", "#30D158", "#FFD60A"]
private let binPalette = ["#30D158", "#FFD60A", "#0A84FF", "#8E8E93", "#A2845E", "#FF9F0A"]

/// Agenda et travail : accès à l'agenda et aux contacts, calendriers affichés, calendrier de sa copine, et le
/// lien vers les congés et les sites.
struct CalendarSettingsView: View {
    @Environment(AppServices.self) private var services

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
                }
                LabeledContent("Contacts", value: services.contacts.health.message ?? "Relié")
                if case .notConfigured = services.contacts.health {
                    Button("Autoriser l'accès aux contacts") {
                        Task { await services.contacts.requestAccess() }
                    }
                }
            } header: {
                Text("Accès")
            } footer: {
                Text("Un accès refusé se rétablit dans les Réglages de l'iPad, Totem.")
            }

            Section {
                Picker("Agenda sur l'accueil", selection: homeFormat) {
                    ForEach(HomeAgendaFormat.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Agenda sur l'accueil")
            } footer: {
                Text("Journée : les rendez-vous du jour dans une carte. Semaine : les sept prochains jours sur toute la largeur. Si la place manque, l'accueil repasse seul à la journée.")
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
                    }
                } header: {
                    Text("Calendriers sur l'accueil")
                } footer: {
                    Text("Le calendrier de sa copine reste toujours affiché.")
                }

                Section {
                    Picker("Calendrier", selection: partnerBinding) {
                        Text("Aucun").tag(String?.none)
                        ForEach(calendar.calendars) { info in
                            Text(info.title).tag(String?.some(info.id))
                        }
                    }
                    HStack(spacing: 4) {
                        Text("Couleur")
                        Spacer()
                        ForEach(partnerPalette, id: \.self) { hex in
                            ColorSwatch(hex: hex, isActive: settings.partnerColorHex == hex) {
                                update { $0.partnerColorHex = hex }
                            }
                        }
                    }
                } header: {
                    Text("Calendrier de sa copine")
                }

                Section {
                    LabeledContent("Calendrier", value: DayStatusRules.totemCalendarTitle)
                } header: {
                    Text("Statuts du jour")
                } footer: {
                    Text("RTT, CP, JTT et Limoges sont posés en journées entières dans le calendrier « Totem ».")
                }
            }

            Section {
                SettingsLink(subpage: .work)
            } header: {
                Text("Travail")
            } footer: {
                Text("Droits RTT et CP, quotas JTT et Limoges, sites surveillés.")
            }
        }
    }

    private var homeFormat: Binding<HomeAgendaFormat> {
        let settings = services.settings
        return Binding { settings.value.calendar.homeFormat } set: { settings.value.calendar.homeFormat = $0 }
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
            } header: {
                Text("Bacs")
            } footer: {
                Text("Balayer un bac vers la gauche pour le supprimer.")
            }

            Section {
                DatePicker("Heure du rappel", selection: reminderBinding(time: time), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, time.timeZone)
                    .environment(\.locale, Locale(identifier: "fr_FR"))
            } header: {
                Text("Rappel")
            } footer: {
                Text("La veille de la collecte, à partir de cette heure et jusqu'au lendemain midi, sauf bac marqué « Fait ».")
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
