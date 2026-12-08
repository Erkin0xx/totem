import SwiftUI

/// Rappel de l'accueil : dates importantes des 7 prochains jours, avec l'idée de Claude si elle est
/// arrivée. Rien à rappeler : la carte ne prend aucune place.
struct HomeImportantDatesCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let center = services.importantDates!
            let items = center.upcoming(now: context.date, withinDays: ImportantDateRules.reminderLeadDays)
            if !items.isEmpty {
                Card(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        CardSymbol("star.fill", label: "Dates importantes cette semaine")
                        ForEach(items.prefix(2)) { item in
                            ImportantDateRow(item: item, idea: center.ideaStatus(for: item), compact: true)
                        }
                    }
                }
            }
        }
    }
}

/// Carte de la page Quotidien : les prochaines dates importantes de l'année.
struct ImportantDatesLifeCard: View {
    static let limit = 5

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let center = services.importantDates!
            let items = Array(center.upcoming(now: context.date).prefix(Self.limit))
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle("Dates importantes")
                    if items.isEmpty {
                        Text("Aucune date. Les ajouter dans Réglages > Partage et dates.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                    } else {
                        ForEach(items) { item in
                            ImportantDateRow(item: item, idea: center.ideaStatus(for: item), compact: false)
                        }
                    }
                }
            }
        }
    }
}

private struct ImportantDateRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let item: UpcomingImportantDate
    let idea: ImportantDatesCenter.IdeaStatus
    let compact: Bool

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let soon = item.daysUntil <= ImportantDateRules.reminderLeadDays
        // Aujourd'hui ou demain : capsule blanche, comme les anniversaires ; dans la semaine : capsule neutre.
        // Plus d'orange : une date qui approche n'est pas une alerte, et l'accueil garde ses deux couleurs
        // sémantiques pour ce qui en est une.
        let imminent = item.daysUntil <= 1
        HStack(alignment: .top, spacing: 12) {
            if !compact {
                Image(systemName: item.date.isYearly ? "heart.fill" : "calendar")
                    .font(.system(size: 17))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.date.label)
                        .font(compact ? TotemFont.bodyBold : TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(compact ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: compact)
                    Spacer(minLength: 4)
                    let ink = imminent ? theme.colors.primaryText : (soon ? theme.colors.text : theme.colors.textMuted)
                    Text(ImportantDateRules.countdown(item))
                        .font(TotemFont.captionBold)
                        .foregroundStyle(ink)
                        .padding(.horizontal, soon ? 8 : 0)
                        .frame(height: 22)
                        .background(imminent ? theme.colors.primary : (soon ? theme.colors.surface2 : Color.clear),
                                    in: Capsule())
                        .fixedSize()
                }
                if compact {
                    WordClippedText(text: ImportantDateRules.detail(item, format: format), font: TotemFont.caption,
                                    size: 13)
                        .foregroundStyle(theme.colors.textMuted)
                } else {
                    Text(ImportantDateRules.detail(item, format: format))
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                }
                ideaLine
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var ideaLine: some View {
        switch idea {
        case .none:
            EmptyView()
        case .requested:
            Text("Idée demandée à Claude.")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
        case .idea(let text):
            // Deux lignes, coupées à une fin de mot : l'idée entière se lit sur la page Quotidien.
            WordClippedText(text: text, prefix: Text("Idée de Claude : ").bold(), font: TotemFont.caption, size: 13)
                .foregroundStyle(theme.colors.text)
        }
    }
}

/// Réglages : dates importantes (ajout, modification, suppression) et rappel du partage depuis l'iPhone.
struct SharingSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var editingId: ImportantDate.ID?
    @State private var label = ""
    @State private var day = Date()
    @State private var isYearly = true
    @State private var person = ""
    @State private var error: String?

    var body: some View {
        let center = services.importantDates!
        let time = services.environment.time
        let format = FrenchFormat(time: time)
        let rows = ImportantDateRules.settingsListing(center.dates, now: services.environment.clock.now, time: time)
        Form {
            Section {
                if rows.isEmpty {
                    Text("Aucune date importante.")
                        .foregroundStyle(theme.colors.textMuted)
                }
                ForEach(rows) { row in
                    Button {
                        edit(row.date)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.date.label)
                                .foregroundStyle(row.next == nil ? theme.colors.textMuted : theme.colors.text)
                            Text(ImportantDateRules.settingsDetail(row, format: format))
                                .font(.footnote)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    for index in offsets { center.remove(rows[index].date.id) }
                    if let editingId, !center.dates.contains(where: { $0.id == editingId }) { resetForm() }
                }
            } header: {
                Text("Dates importantes")
            } footer: {
                Text("Rappel sur l'accueil la semaine avant, et notification iPhone 7 jours avant à 9 h. Si Supabase est branché, une idée est demandée à Claude ; elle s'affiche ici et arrive sur l'iPhone. Toucher une date pour la modifier.")
            }

            Section {
                TextField("Libellé (Anniversaire de rencontre...)", text: $label)
                    .frame(minHeight: 44)
                DatePicker("Date", selection: $day, displayedComponents: .date)
                    .environment(\.timeZone, time.timeZone)
                    .environment(\.calendar, time.calendar)
                    .environment(\.locale, Locale(identifier: "fr_FR"))
                    .frame(minHeight: 44)
                Toggle("Chaque année", isOn: $isYearly)
                    .frame(minHeight: 44)
                TextField("Personne concernée (facultatif)", text: $person)
                    .frame(minHeight: 44)
                HStack {
                    Button(editingId == nil ? "Ajouter" : "Enregistrer") { save() }
                        .disabled(label.nonEmptyTrimmed == nil)
                    if editingId != nil {
                        Spacer()
                        Button("Annuler", role: .cancel) { resetForm() }
                    }
                }
                .frame(minHeight: 44)
                if let error {
                    Text(error).foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text(editingId == nil ? "Nouvelle date" : "Modifier la date")
            } footer: {
                Text("Pour une date annuelle, l'année est celle d'origine : elle sert à compter les années. Un 29 février annuel est fêté le 28 février les autres années.")
            }

            Section {
                Text("Sa copine peut envoyer un mot, affiché 24 h sur l'accueil, et ajouter des articles à la liste de courses depuis ses raccourcis iPhone « Mot pour Totem » et « Ajouter aux courses ». Son prénom vient de son jeton, créé dans Supabase : voir le guide des raccourcis, paragraphe 10.")
                    .font(.footnote)
                    .foregroundStyle(theme.colors.textMuted)
            } header: {
                Text("Depuis son iPhone")
            }
        }
    }

    private func edit(_ date: ImportantDate) {
        let time = services.environment.time
        editingId = date.id
        label = date.label
        isYearly = date.isYearly
        person = date.person ?? ""
        day = time.calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)) ?? day
        error = nil
    }

    private func save() {
        let parts = services.environment.time.calendar.dateComponents([.year, .month, .day], from: day)
        let date = ImportantDate(id: editingId ?? UUID(), label: label, year: parts.year ?? 0, month: parts.month ?? 0,
                                 day: parts.day ?? 0, isYearly: isYearly, person: person)
        guard services.importantDates.save(date) else {
            error = "Date invalide : libellé vide ou jour inexistant."
            return
        }
        resetForm()
    }

    private func resetForm() {
        editingId = nil
        label = ""
        person = ""
        isYearly = true
        error = nil
    }
}
