import SwiftUI

/// Réglages « Vie administrative » : données saisies sur l'iPad et zone des vacances scolaires.
struct AdminSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let data = services.admin.data
        Form {
            if let error = services.admin.saveError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(theme.colors.danger)
                        .frame(minHeight: theme.space.minTouch, alignment: .leading)
                }
            }
            Section {
                NavigationLink { SubscriptionsEditor() } label: {
                    LabeledContent("Abonnements", value: "\(data.subscriptions.count)")
                }
                .frame(minHeight: theme.space.minTouch)
                NavigationLink { DeadlinesEditor() } label: {
                    LabeledContent("Échéances administratives", value: "\(data.deadlines.count)")
                }
                .frame(minHeight: theme.space.minTouch)
                NavigationLink { SavingsEditor() } label: {
                    LabeledContent("Objectifs d'épargne", value: "\(data.goals.count)")
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Saisie")
            } footer: {
                Text("Enregistré sur l'iPad seulement. Les cartes de la page Quotidien ouvrent aussi ces listes.")
            }

            Section {
                Picker("Zone", selection: zone) {
                    ForEach(SchoolZone.all, id: \.self) { Text($0).tag($0) }
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Vacances scolaires")
            } footer: {
                Text("Calendrier officiel de l'Éducation nationale (data.education.gouv.fr, sans clé), relu une fois par semaine au plus. Toulouse est en zone C.")
            }
        }
    }

    private var zone: Binding<String> {
        Binding {
            services.settings.value.admin.schoolZone
        } set: { zone in
            services.settings.value.admin.schoolZone = zone
            Task { await services.schoolHolidays.refreshIfNeeded(zone: zone) }
        }
    }
}

/// Éditeur ouvert en feuille depuis une carte de la page Quotidien.
struct AdminEditorSheet: View {
    let kind: AdminEditorKind
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            editor
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Fermer") { dismiss() }
                            .font(TotemFont.bodyBold)
                    }
                }
        }
        .tint(theme.colors.accent)
    }

    @ViewBuilder
    private var editor: some View {
        switch kind {
        case .subscriptions: SubscriptionsEditor()
        case .deadlines: DeadlinesEditor()
        case .goals: SavingsEditor()
        }
    }
}

/// Dates des formulaires à l'heure de Paris, en français.
private struct ParisDates: ViewModifier {
    let time: TimeContext

    func body(content: Content) -> some View {
        content
            .environment(\.timeZone, time.timeZone)
            .environment(\.calendar, time.calendar)
            .environment(\.locale, Locale(identifier: "fr_FR"))
    }
}

private struct AddButton: View {
    let label: String
    let destination: () -> AnyView

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            Label(label, systemImage: "plus")
                .font(TotemFont.bodyBold)
        }
    }
}

// MARK: Abonnements

struct SubscriptionsEditor: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let time = services.environment.time
        let format = FrenchFormat(time: time)
        let subscriptions = services.admin.data.subscriptions.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let now = services.environment.clock.now
        List {
            Section {
                LabeledContent("Total mensuel équivalent", value: format.euros(SubscriptionRules.monthlyTotal(subscriptions), alwaysCents: true))
                    .frame(minHeight: theme.space.minTouch)
            } footer: {
                Text("Un abonnement annuel compte pour un douzième, un trimestriel pour un tiers. Les résiliés n'y entrent pas.")
            }
            ForEach([true, false], id: \.self) { active in
                let items = subscriptions.filter { $0.isActive == active }
                if !items.isEmpty {
                    Section(active ? "Actifs" : "Résiliés") {
                        ForEach(items) { subscription in
                            NavigationLink { SubscriptionForm(subscription: subscription, today: now) } label: {
                                row(subscription, now: now, format: format)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets { services.admin.deleteSubscription(items[index].id) }
                        }
                    }
                }
            }
            if subscriptions.isEmpty {
                Text("Aucun abonnement. Touchez « Ajouter » pour en saisir un.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Abonnements")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                AddButton(label: "Ajouter") { AnyView(SubscriptionForm(subscription: nil, today: now)) }
            }
        }
    }

    private func row(_ subscription: Subscription, now: Date, format: FrenchFormat) -> some View {
        let time = services.environment.time
        let next = SubscriptionRules.nextDue(subscription, onOrAfter: now, time: time)
        return HStack(spacing: 14) {
            Image(systemName: subscription.category.systemImage)
                .frame(width: 28)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(subscription.name.nonEmptyTrimmed ?? "Sans nom")
                    .font(TotemFont.bodyBold)
                Text(subscription.isActive ? "Prochaine échéance : \(AdminFormat(time: time).day(next, now: now))" : "Résilié")
                    .font(TotemFont.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(SubscriptionFormText.amount(subscription, format: format))
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: theme.space.minTouch)
    }
}

enum SubscriptionFormText {
    /// « 13,49 € par mois », « 216 € par an », « 54 € tous les 3 mois ».
    static func amount(_ subscription: Subscription, format: FrenchFormat) -> String {
        let amount = format.euros(subscription.amount)
        return switch subscription.period {
        case .monthly: "\(amount) par mois"
        case .yearly: "\(amount) par an"
        case .custom: "\(amount) tous les \(subscription.months) mois"
        }
    }
}

struct SubscriptionForm: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    private let isNew: Bool
    @State private var draft: Subscription
    @State private var amountText: String
    @State private var confirmsDelete = false

    init(subscription: Subscription?, today: Date) {
        isNew = subscription == nil
        let value = subscription ?? Subscription(name: "", amount: 0, period: .monthly, nextDue: today)
        _draft = State(initialValue: value)
        _amountText = State(initialValue: AmountInput.text(value.amount))
    }

    var body: some View {
        let time = services.environment.time
        let format = FrenchFormat(time: time)
        let amount = AmountInput.parse(amountText)
        Form {
            Section("Abonnement") {
                TextField("Nom (Netflix, box internet...)", text: $draft.name)
                    .font(TotemFont.tileName)
                    .frame(minHeight: theme.space.minTouch)
                HStack {
                    TextField("Montant à chaque échéance", text: $amountText)
                        .keyboardType(.decimalPad)
                    Text("€").foregroundStyle(.secondary)
                }
                .font(TotemFont.tileName)
                .frame(minHeight: theme.space.minTouch)
                Picker("Catégorie", selection: $draft.category) {
                    ForEach(SubscriptionCategory.allCases) { category in
                        Label(category.label, systemImage: category.systemImage).tag(category)
                    }
                }
                .frame(minHeight: theme.space.minTouch)
            }
            Section {
                Picker("Périodicité", selection: $draft.period) {
                    ForEach(BillingPeriod.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: theme.space.minTouch)
                if draft.period == .custom {
                    Stepper("Tous les \(draft.intervalMonths) mois", value: $draft.intervalMonths, in: 2...24)
                        .frame(minHeight: theme.space.minTouch)
                }
                DatePicker("Prochaine échéance", selection: $draft.nextDue, displayedComponents: .date)
                    .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Prélèvement")
            } footer: {
                if let amount {
                    Text("Équivalent mensuel : \(format.euros(amount / Double(draft.months), alwaysCents: true)).")
                }
            }
            Section {
                Toggle("Abonnement actif", isOn: $draft.isActive)
                    .frame(minHeight: theme.space.minTouch)
            } footer: {
                Text("Un abonnement résilié reste dans la liste pour mémoire, hors du total.")
            }
            if !isNew {
                Section {
                    Button("Supprimer l'abonnement", role: .destructive) { confirmsDelete = true }
                        .frame(minHeight: theme.space.minTouch)
                }
            }
        }
        .modifier(ParisDates(time: time))
        .navigationTitle(isNew ? "Nouvel abonnement" : (draft.name.nonEmptyTrimmed ?? "Abonnement"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { save(amount: amount) }
                    .font(TotemFont.bodyBold)
                    .disabled(draft.name.nonEmptyTrimmed == nil || amount == nil)
            }
        }
        .confirmationDialog("Supprimer cet abonnement ?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                services.admin.deleteSubscription(draft.id)
                dismiss()
            }
        }
    }

    private func save(amount: Double?) {
        guard let amount, let name = draft.name.nonEmptyTrimmed else { return }
        var value = draft
        value.name = name
        value.amount = amount
        value.nextDue = services.environment.time.startOfDay(draft.nextDue)
        services.admin.save(value)
        dismiss()
    }
}

// MARK: Échéances

struct DeadlinesEditor: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let time = services.environment.time
        let now = services.environment.clock.now
        let text = AdminFormat(time: time)
        let deadlines = services.admin.data.deadlines
        let upcoming = DeadlineRules.upcoming(deadlines, now: now, time: time)
        let past = deadlines.filter { deadline in !upcoming.contains { $0.deadline.id == deadline.id } }
        List {
            if !upcoming.isEmpty {
                Section("À venir") {
                    ForEach(upcoming) { due in
                        NavigationLink { DeadlineForm(deadline: due.deadline, today: now) } label: {
                            row(due.deadline, detail: "\(text.day(due.date, now: now)), \(text.countdown(due.daysLeft).lowercased())")
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { services.admin.deleteDeadline(upcoming[index].deadline.id) }
                    }
                }
            }
            if !past.isEmpty {
                Section("Passées") {
                    ForEach(past) { deadline in
                        NavigationLink { DeadlineForm(deadline: deadline, today: now) } label: {
                            row(deadline, detail: text.day(deadline.date, now: now))
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { services.admin.deleteDeadline(past[index].id) }
                    }
                }
            }
            if deadlines.isEmpty {
                Text("Aucune échéance. Touchez « Ajouter » : assurance, contrôle technique, impôts, passeport...")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Échéances administratives")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                AddButton(label: "Ajouter") { AnyView(DeadlineForm(deadline: nil, today: now)) }
            }
        }
    }

    private func row(_ deadline: AdminDeadline, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(deadline.title.nonEmptyTrimmed ?? "Échéance")
                .font(TotemFont.bodyBold)
            Text(detail + (deadline.recursYearly ? ", chaque année" : ""))
                .font(TotemFont.caption)
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: theme.space.minTouch, alignment: .leading)
    }
}

struct DeadlineForm: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    private let isNew: Bool
    @State private var draft: AdminDeadline
    @State private var confirmsDelete = false

    static let suggestions = [
        "Assurance auto", "Assurance habitation", "Contrôle technique", "Déclaration de revenus", "Taxe foncière",
        "Déclaration URSSAF", "Passeport", "Carte d'identité", "Permis de conduire",
    ]
    static let reminderChoices = [0, 7, 14, 30, 60, 90]

    init(deadline: AdminDeadline?, today: Date) {
        isNew = deadline == nil
        _draft = State(initialValue: deadline ?? AdminDeadline(title: "", date: today))
    }

    var body: some View {
        let time = services.environment.time
        Form {
            Section("Échéance") {
                TextField("Libellé", text: $draft.title)
                    .font(TotemFont.tileName)
                    .frame(minHeight: theme.space.minTouch)
                if isNew {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(Self.suggestions, id: \.self) { suggestion in
                                Button {
                                    draft.title = suggestion
                                    draft.recursYearly = suggestion.hasPrefix("Assurance") || suggestion.hasPrefix("Déclaration")
                                        || suggestion == "Taxe foncière"
                                } label: {
                                    Text(suggestion)
                                        .frame(minHeight: 44)
                                        .padding(.horizontal, 4)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                    .frame(minHeight: theme.space.minTouch)
                Toggle("Revient chaque année", isOn: $draft.recursYearly)
                    .frame(minHeight: theme.space.minTouch)
            }
            Section {
                Picker("Premier rappel", selection: $draft.reminderDaysBefore) {
                    ForEach(choices, id: \.self) { days in
                        Text(Self.reminderLabel(days)).tag(days)
                    }
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Rappel sur l'iPhone")
            } footer: {
                Text("Une notification le jour du rappel et une la veille, une seule fois chacune, à partir de 9 h.")
            }
            if !isNew {
                Section {
                    Button("Supprimer l'échéance", role: .destructive) { confirmsDelete = true }
                        .frame(minHeight: theme.space.minTouch)
                }
            }
        }
        .modifier(ParisDates(time: time))
        .navigationTitle(isNew ? "Nouvelle échéance" : (draft.title.nonEmptyTrimmed ?? "Échéance"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { save() }
                    .font(TotemFont.bodyBold)
                    .disabled(draft.title.nonEmptyTrimmed == nil)
            }
        }
        .confirmationDialog("Supprimer cette échéance ?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                services.admin.deleteDeadline(draft.id)
                dismiss()
            }
        }
    }

    private var choices: [Int] {
        Self.reminderChoices.contains(draft.reminderDaysBefore)
            ? Self.reminderChoices
            : (Self.reminderChoices + [draft.reminderDaysBefore]).sorted()
    }

    static func reminderLabel(_ days: Int) -> String {
        switch days {
        case ...1: "La veille seulement"
        case 7: "Une semaine avant"
        case 14: "Deux semaines avant"
        case 30: "Un mois avant"
        case 60: "Deux mois avant"
        case 90: "Trois mois avant"
        default: "\(days) jours avant"
        }
    }

    private func save() {
        guard let title = draft.title.nonEmptyTrimmed else { return }
        var value = draft
        value.title = title
        value.date = services.environment.time.startOfDay(draft.date)
        services.admin.save(value)
        dismiss()
    }
}

// MARK: Épargne

struct SavingsEditor: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let time = services.environment.time
        let now = services.environment.clock.now
        let text = AdminFormat(time: time)
        let goals = services.admin.data.goals
        List {
            Section {
                ForEach(goals) { goal in
                    NavigationLink { SavingsGoalForm(goal: goal, today: now) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(goal.name.nonEmptyTrimmed ?? "Objectif")
                                .font(TotemFont.bodyBold)
                            Text("\(text.format.euros(goal.current)) sur \(text.format.euros(goal.target)), "
                                 + text.savingsLine(SavingsRules.progress(goal, now: now, time: time), goal: goal, now: now).lowercased())
                                .font(TotemFont.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: theme.space.minTouch, alignment: .leading)
                    }
                }
                .onDelete { offsets in
                    for index in offsets { services.admin.deleteGoal(goals[index].id) }
                }
            } footer: {
                Text("Montants tenus à la main, sans lien bancaire.")
            }
            if goals.isEmpty {
                Text("Aucun objectif. Touchez « Ajouter » : un voyage, un achat, une réserve.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Objectifs d'épargne")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                AddButton(label: "Ajouter") { AnyView(SavingsGoalForm(goal: nil, today: now)) }
            }
        }
    }
}

struct SavingsGoalForm: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    private let isNew: Bool
    @State private var draft: SavingsGoal
    @State private var targetText: String
    @State private var currentText: String
    @State private var hasDate: Bool
    @State private var date: Date
    @State private var confirmsDelete = false

    static let quickAmounts: [Double] = [50, 100, 500]

    init(goal: SavingsGoal?, today: Date) {
        isNew = goal == nil
        let value = goal ?? SavingsGoal(name: "", target: 0, current: 0, targetDate: nil)
        _draft = State(initialValue: value)
        _targetText = State(initialValue: AmountInput.text(value.target))
        _currentText = State(initialValue: AmountInput.text(value.current))
        _hasDate = State(initialValue: value.targetDate != nil)
        _date = State(initialValue: value.targetDate ?? today.addingTimeInterval(180 * 86_400))
    }

    var body: some View {
        let time = services.environment.time
        let text = AdminFormat(time: time)
        let target = AmountInput.parse(targetText)
        let current = currentText.nonEmptyTrimmed == nil ? 0 : AmountInput.parse(currentText)
        Form {
            Section("Objectif") {
                TextField("Nom (voyage, vélo...)", text: $draft.name)
                    .font(TotemFont.tileName)
                    .frame(minHeight: theme.space.minTouch)
                amountField("Montant visé", text: $targetText)
            }
            Section {
                amountField("Déjà mis de côté", text: $currentText)
                HStack(spacing: 10) {
                    ForEach(Self.quickAmounts, id: \.self) { step in
                        Button {
                            currentText = AmountInput.text((AmountInput.parse(currentText) ?? 0) + step)
                        } label: {
                            Text("+ \(text.format.euros(step))")
                                .frame(minWidth: 60, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } header: {
                Text("Montant actuel")
            }
            Section {
                Toggle("Date cible", isOn: $hasDate)
                    .frame(minHeight: theme.space.minTouch)
                if hasDate {
                    DatePicker("Pour le", selection: $date, displayedComponents: .date)
                        .frame(minHeight: theme.space.minTouch)
                }
            } footer: {
                if let target, let current {
                    let goal = SavingsGoal(name: draft.name, target: target, current: current, targetDate: hasDate ? date : nil)
                    let now = services.environment.clock.now
                    Text(text.savingsLine(SavingsRules.progress(goal, now: now, time: time), goal: goal, now: now) + ".")
                }
            }
            if !isNew {
                Section {
                    Button("Supprimer l'objectif", role: .destructive) { confirmsDelete = true }
                        .frame(minHeight: theme.space.minTouch)
                }
            }
        }
        .modifier(ParisDates(time: time))
        .navigationTitle(isNew ? "Nouvel objectif" : (draft.name.nonEmptyTrimmed ?? "Objectif"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { save(target: target, current: current) }
                    .font(TotemFont.bodyBold)
                    .disabled(draft.name.nonEmptyTrimmed == nil || (target ?? 0) <= 0 || current == nil)
            }
        }
        .confirmationDialog("Supprimer cet objectif ?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                services.admin.deleteGoal(draft.id)
                dismiss()
            }
        }
    }

    private func amountField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            TextField(label, text: text)
                .keyboardType(.decimalPad)
            Text("€").foregroundStyle(.secondary)
        }
        .font(TotemFont.tileName)
        .frame(minHeight: theme.space.minTouch)
    }

    private func save(target: Double?, current: Double?) {
        guard let name = draft.name.nonEmptyTrimmed, let target, target > 0, let current else { return }
        var value = draft
        value.name = name
        value.target = target
        value.current = current
        value.targetDate = hasDate ? services.environment.time.startOfDay(date) : nil
        services.admin.save(value)
        dismiss()
    }
}
