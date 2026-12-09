import SwiftUI

/// Réglages Travail : droits RTT et CP, quotas JTT et Limoges, sites surveillés et cadence.
struct WorkSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var newSite = ""
    @State private var siteError: String?

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            allowanceSection(.rtt, allowance: $settings.value.work.rtt)
            allowanceSection(.cp, allowance: $settings.value.work.cp)
            quotaSection(work: $settings.value.work)
            sitesSection
            checkSection(work: $settings.value.work)
            Section {
                Text("Ponts : 4 jours posés au plus, au moins 2,5 jours de repos par jour posé, dans la limite des RTT restants.")
                Text("Sa copine est libre un jour de congé ou sans travail dans son calendrier, choisi dans Agenda et travail.")
            } header: {
                Text("Règles")
            }
            .font(.footnote)
            .foregroundStyle(theme.colors.textMuted)
        }
    }

    // MARK: Congés

    private func allowanceSection(_ kind: DayStatusKind, allowance: Binding<LeaveAllowance>) -> some View {
        Section {
            amountStepper("Droits de l'année", value: allowance.entitlement)
            amountStepper("Report saisi à la main", value: allowance.carryOver)
            amountStepper("Déjà pris hors agenda", value: allowance.takenOutsideAgenda)
        } header: {
            Text(kind.title)
        } footer: {
            if kind == .rtt {
                Text("Année civile, décomptée de l'agenda. Demi-journée : « RTT matin », « RTT après-midi » ou « 1/2 RTT ».")
            } else {
                Text("Même règle avec CP. Sans droits saisis, la carte compte les jours pris et à venir.")
            }
        }
    }

    private func quotaSection(work: Binding<WorkSettings>) -> some View {
        Section {
            quotaRow("JTT (télétravail)", value: work.jttQuota)
            quotaRow("Limoges", value: work.limogesQuota)
        } header: {
            Text("JTT et Limoges")
        } footer: {
            Text("Facultatif : sans quota, la carte montre seulement le nombre de jours de l'année.")
        }
    }

    @ViewBuilder
    private func quotaRow(_ title: String, value: Binding<Double?>) -> some View {
        Toggle("Quota \(title)", isOn: Binding(
            get: { value.wrappedValue != nil },
            set: { value.wrappedValue = $0 ? (value.wrappedValue ?? 40) : nil }
        ))
        if let quota = value.wrappedValue {
            Stepper(value: Binding(get: { quota }, set: { value.wrappedValue = $0 }), in: 0...260, step: 1) {
                LabeledContent("Jours par an", value: LeaveRules.amountText(quota))
                    .monospacedDigit()
            }
        }
    }

    private func amountStepper(_ title: String, value: Binding<Double>) -> some View {
        Stepper(value: value, in: 0...80, step: 0.5) {
            LabeledContent(title, value: LeaveRules.amountText(value.wrappedValue))
                .monospacedDigit()
        }
    }

    // MARK: Sites

    private var sitesSection: some View {
        let sites = services.settings.value.work.sites
        return Section {
            ForEach(sites) { site in
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.label)
                    Text(site.url.absoluteString)
                        .font(.footnote)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .onDelete { offsets in
                services.settings.value.work.sites.remove(atOffsets: offsets)
                services.sites.reconfigure()
            }
            HStack(spacing: 12) {
                TextField("client.fr", text: $newSite)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onSubmit(addSite)
                Button("Ajouter", action: addSite)
                    .disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let siteError {
                Text(siteError).foregroundStyle(theme.colors.danger)
            }
        } header: {
            Text("Sites surveillés")
        } footer: {
            Text("Un site est tombé après deux échecs de suite. Balayer une ligne pour la retirer.")
        }
    }

    private func addSite() {
        guard let url = SiteRules.normalize(newSite) else {
            siteError = "Adresse illisible : saisir par exemple client.fr ou https://www.client.fr."
            return
        }
        guard !services.settings.value.work.sites.contains(where: { $0.url == url }) else {
            siteError = "Ce site est déjà dans la liste."
            return
        }
        services.settings.value.work.sites.append(MonitoredSite(url: url))
        newSite = ""
        siteError = nil
        services.sites.reconfigure()
    }

    // MARK: Vérification

    private func checkSection(work: Binding<WorkSettings>) -> some View {
        Section {
            Stepper(value: work.checkMinutes, in: SitePolicy.checkRange, step: 5) {
                LabeledContent("Vérifier toutes les", value: "\(work.wrappedValue.checkMinutes) min")
                    .monospacedDigit()
            }
            Button {
                Task { await services.sites.checkNow() }
            } label: {
                Text(services.sites.isChecking ? "Vérification en cours" : "Vérifier maintenant")
            }
            .disabled(services.sites.isChecking || services.settings.value.work.sites.isEmpty)
        } header: {
            Text("Vérification")
        } footer: {
            Text("Site tombé ou rétabli, certificat ou domaine bientôt expiré : notification sur l'iPhone.")
        }
    }
}
