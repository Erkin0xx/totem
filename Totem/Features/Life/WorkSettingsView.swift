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
                Text("Ponts : jours ouvrés entre deux périodes de repos autour d'un jour férié, 4 jours à poser au plus, au moins 2,5 jours de repos par jour posé, dans la limite des RTT restants de chaque année (année suivante : droits saisis moins les RTT déjà posés).")
                Text("Sa copine est libre un jour si son calendrier montre un congé (congé, CP, RTT, vacances, repos, off...) ou aucun événement de travail (travail, télétravail, JTT, boulot, bureau, garde...). Son calendrier se choisit dans Réglages, Agenda.")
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
                Text("Année civile, remise à zéro chaque 1er janvier, suivi à partir du 1er janvier 2027 : un statut posé avant n'est jamais compté. Décomptés depuis l'agenda, jours ouvrés seulement. Demi-journée : « RTT matin », « RTT après-midi » ou « 1/2 RTT ». Le report n'est jamais calculé : le saisir ici chaque année s'il y en a un.")
            } else {
                Text("Même règle avec CP. Sans droits saisis, la carte compte seulement les jours pris et à venir.")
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
            Text("Jours pris et à venir dans l'année. Le quota est facultatif : sans quota, la carte montre seulement le nombre de jours.")
        }
    }

    @ViewBuilder
    private func quotaRow(_ title: String, value: Binding<Double?>) -> some View {
        Toggle("Quota \(title)", isOn: Binding(
            get: { value.wrappedValue != nil },
            set: { value.wrappedValue = $0 ? (value.wrappedValue ?? 40) : nil }
        ))
        .frame(minHeight: theme.space.minTouch)
        if let quota = value.wrappedValue {
            Stepper(value: Binding(get: { quota }, set: { value.wrappedValue = $0 }), in: 0...260, step: 1) {
                LabeledContent("Jours par an", value: LeaveRules.amountText(quota))
                    .monospacedDigit()
            }
            .frame(minHeight: theme.space.minTouch)
        }
    }

    private func amountStepper(_ title: String, value: Binding<Double>) -> some View {
        Stepper(value: value, in: 0...80, step: 0.5) {
            LabeledContent(title, value: LeaveRules.amountText(value.wrappedValue))
                .monospacedDigit()
        }
        .frame(minHeight: theme.space.minTouch)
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
                .frame(minHeight: theme.space.minTouch, alignment: .leading)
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
            .frame(minHeight: theme.space.minTouch)
            if let siteError {
                Text(siteError).foregroundStyle(theme.colors.danger)
            }
        } header: {
            Text("Sites surveillés")
        } footer: {
            Text("Vérification HTTPS toutes les \(services.settings.value.work.checkMinutes) min tant que l'app est au premier plan, jamais pendant Bonne nuit. Un site est déclaré tombé après deux échecs de suite ; si internet manque à la maison, les échecs ne comptent pas. Certificat et domaine : alerte une fois par jour à moins de 14 jours de l'échéance. Balayer une ligne pour la retirer.")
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
            .frame(minHeight: theme.space.minTouch)
            Button {
                Task { await services.sites.checkNow() }
            } label: {
                Text(services.sites.isChecking ? "Vérification en cours" : "Vérifier maintenant")
            }
            .disabled(services.sites.isChecking || services.settings.value.work.sites.isEmpty)
            .frame(minHeight: theme.space.minTouch)
        } header: {
            Text("Vérification")
        } footer: {
            Text("Site tombé ou rétabli, certificat ou domaine bientôt expiré : notification sur l'iPhone, rien d'autre.")
        }
    }
}
