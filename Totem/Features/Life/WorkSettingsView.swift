import SwiftUI

/// Réglages Travail : droits RTT et CP, sites surveillés, lampe d'alerte et cadence.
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
            sitesSection
            alertSection(work: $settings.value.work)
            Section {
                Text("Ponts : jours ouvrés entre deux périodes de repos autour d'un jour férié, 4 jours à poser au plus, au moins 2,5 jours de repos par jour posé, dans la limite des RTT restants.")
                Text("Sa copine est libre un jour si son calendrier montre un congé (congé, CP, RTT, vacances, repos, off...) ou aucun événement de travail (travail, boulot, bureau, garde, astreinte...). Son calendrier se choisit dans Réglages, Agenda.")
            } header: {
                Text("Règles")
            }
            .font(.footnote)
            .foregroundStyle(theme.colors.textMuted)
        }
    }

    // MARK: Congés

    private func allowanceSection(_ kind: LeaveKind, allowance: Binding<LeaveAllowance>) -> some View {
        Section {
            amountStepper("Droits de la période", value: allowance.entitlement)
            amountStepper("Solde initial reporté", value: allowance.carryOver)
            amountStepper("Déjà pris hors agenda", value: allowance.takenOutsideAgenda)
            Picker("Période", selection: allowance.period) {
                ForEach(LeavePeriodKind.allCases) { period in
                    Text(period.label).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: theme.space.minTouch)
        } header: {
            Text(kind.title)
        } footer: {
            if kind == .rtt {
                Text("Décomptés depuis l'agenda : événements « toute la journée » titrés RTT, jours ouvrés seulement. Demi-journée : « RTT matin », « RTT après-midi » ou « 1/2 RTT », ou un événement à heure fixe titré RTT.")
            } else {
                Text("Même règle avec CP. Sans droits saisis, la carte reste vide en Réel ; la démo montre des valeurs d'exemple.")
            }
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
            Text("Vérification HTTPS toutes les \(services.settings.value.work.checkMinutes) min tant que l'app est au premier plan, jamais pendant Bonne nuit. Un site est déclaré tombé après deux échecs de suite. Certificat et domaine : alerte une fois par jour à moins de 14 jours de l'échéance. Balayer une ligne pour la retirer.")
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

    // MARK: Alerte

    private func alertSection(work: Binding<WorkSettings>) -> some View {
        let hue = services.hue
        let candidates = hue.lights.filter { $0.id != hue.chargerPlugId }
        return Section {
            Picker("Lampe d'alerte", selection: work.alertLightId) {
                Text("Aucune").tag(String?.none)
                ForEach(candidates) { light in
                    Text(light.roomName.map { "\(light.name) (\($0))" } ?? light.name).tag(String?.some(light.id))
                }
            }
            .frame(minHeight: theme.space.minTouch)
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
            Text("Alerte")
        } footer: {
            Text("Site tombé : notification sur l'iPhone et lampe au rouge, sauf pendant une absence. Au retour de tous les sites, la lampe retrouve son état d'avant si elle est encore allumée. La prise du chargeur n'est jamais proposée.")
        }
    }
}
