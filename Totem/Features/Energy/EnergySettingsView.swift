import SwiftUI

/// Réglages Énergie : jeton Conso API (trousseau), PRM, prix du kWh, test de connexion,
/// et rappel des démarches côté Enedis.
struct EnergySettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var tokenInput = ""
    @State private var hasToken = false
    @State private var prmInput = ""
    @State private var priceInput = ""
    @State private var outcome: EnergyTestOutcome?
    @State private var isTesting = false
    @State private var saveError: String?

    var body: some View {
        let format = EnergyFormat(time: services.environment.time)
        Form {
            Section {
                HStack {
                    Label(hasToken ? "Jeton enregistré" : "Aucun jeton", systemImage: hasToken ? "checkmark.seal" : "key")
                        .foregroundStyle(hasToken ? theme.colors.positive : theme.colors.textMuted)
                    Spacer()
                    if hasToken {
                        Button("Effacer", role: .destructive) { saveToken(nil) }
                            .frame(minHeight: 44)
                    }
                }
                .frame(minHeight: 44)
                HStack {
                    SecureField(hasToken ? "Remplacer le jeton" : "Coller le jeton", text: $tokenInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { saveToken(tokenInput) }
                    Button("Enregistrer") { saveToken(tokenInput) }
                        .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .frame(minHeight: 44)
                }
                .frame(minHeight: 44)
                if let saveError {
                    Text(saveError).foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text("Jeton Conso API")
            } footer: {
                Text("Rangé dans le trousseau de l'iPad, jamais réaffiché.")
            }

            Section {
                TextField("14 chiffres", text: $prmInput)
                    .keyboardType(.numberPad)
                    .font(TotemFont.body.monospacedDigit())
                    .frame(minHeight: 44)
                    .onChange(of: prmInput) { _, text in savePRM(text) }
                    .accessibilityLabel("Numéro PRM")
                if let problem = prmProblem {
                    Text(problem).foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text("PRM du compteur Linky")
            } footer: {
                Text("Point de livraison, 14 chiffres : sur la facture d'électricité, ou sur le Linky en appuyant sur la touche + jusqu'à « Numéro de PRM ».")
            }

            Section {
                HStack {
                    TextField("0,2016", text: $priceInput)
                        .keyboardType(.decimalPad)
                        .font(TotemFont.body.monospacedDigit())
                        .onChange(of: priceInput) { _, text in savePrice(text) }
                        .accessibilityLabel("Prix du kilowattheure en euros")
                    Text("€/kWh").foregroundStyle(theme.colors.textMuted)
                }
                .frame(minHeight: 44)
                if !priceInput.isEmpty && EnergyInput.price(priceInput) == nil {
                    Text("Prix entre 0 et 5 euros, par exemple 0,2016.").foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text("Prix du kWh")
            } footer: {
                Text("Prix TTC du kWh sur la facture. Le coût affiché est une estimation, hors abonnement. Réglé : \(format.price(services.settings.value.energy.pricePerKWh)).")
            }

            Section {
                Button {
                    Task { await runTest() }
                } label: {
                    HStack {
                        Text("Tester la connexion")
                        Spacer()
                        if isTesting { ProgressView() }
                    }
                    .frame(minHeight: 44)
                }
                .disabled(isTesting || !hasToken || EnergyInput.normalizedPRM(prmInput) == nil)
                if let outcome {
                    Label(outcome.message, systemImage: outcome.success ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(outcome.success ? theme.colors.positive : theme.colors.danger)
                }
            } header: {
                Text("Test")
            } footer: {
                Text(testFooter)
            }

            Section {
                EnedisStep(number: 1, text: "Ouvrir son espace client Enedis (compte particulier), ou le créer avec le PRM.")
                EnedisStep(number: 2, text: "Sur conso.boris.sh, suivre « Accéder à mon espace Enedis » et donner son accord au partage des données. Le jeton s'affiche à la fin : le coller ci-dessus.")
                EnedisStep(number: 3, text: "Dans l'espace Enedis, gestion des données : activer l'enregistrement et la collecte de la consommation horaire (courbe de charge). Sans cela, seul le total du jour est disponible.")
                EnedisStep(number: 4, text: "Les données d'un jour arrivent le lendemain vers 8 h, parfois plus tard. Les données horaires ne commencent qu'après l'activation.")
            } header: {
                Text("Côté Enedis")
            } footer: {
                Text("Si le consentement échoue, retirer l'accès de Conso API dans « partage de mes données avec des tiers » sur l'espace Enedis, puis recommencer.")
            }
        }
        .onAppear(perform: load)
    }

    private var prmProblem: String? {
        let digits = prmInput.filter { !$0.isWhitespace }
        guard !digits.isEmpty, EnergyInput.normalizedPRM(prmInput) == nil else { return nil }
        return "Le PRM compte 14 chiffres (\(digits.count) saisis)."
    }

    private var testFooter: String {
        let cap = EnergyFetchPolicy.dailyRequestCap
        var text = "Fait un vrai appel à Conso API, compté dans la limite de \(cap) appels par jour (\(requestsToday) aujourd'hui). Conso API bloque sans préavis l'adresse d'une maison qui l'appelle trop ; Totem n'appelle qu'une fois par jour en temps normal."
        if services.energy.mode == .demo {
            text += " Énergie est en mode Démo : passer Énergie en Réel dans Réglages, Démo pour afficher les vraies données."
        }
        return text
    }

    private var requestsToday: Int {
        if let live = services.energy as? LiveEnergyService { return live.requestsToday }
        let time = services.environment.time
        guard let ledger = services.environment.store.load(EnergyRequestLedger.self, key: LiveEnergyService.ledgerKey),
              ledger.day == time.startOfDay(services.environment.clock.now)
        else { return 0 }
        return ledger.requests
    }

    private func load() {
        hasToken = services.environment.secrets.string(for: .consoToken) != nil
        prmInput = services.settings.value.energy.prm
        priceInput = FrenchFormat(time: services.environment.time).decimal(services.settings.value.energy.pricePerKWh, fractionDigits: 4)
    }

    private func saveToken(_ value: String?) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try services.environment.secrets.set(trimmed, for: .consoToken)
            saveError = nil
            tokenInput = ""
            hasToken = !(trimmed ?? "").isEmpty
            outcome = nil
            refreshService()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func savePRM(_ text: String) {
        guard let prm = EnergyInput.normalizedPRM(text) else {
            if text.isEmpty, !services.settings.value.energy.prm.isEmpty {
                services.settings.value.energy.prm = ""
                refreshService()
            }
            return
        }
        guard prm != services.settings.value.energy.prm else { return }
        services.settings.value.energy.prm = prm
        outcome = nil
        refreshService()
    }

    private func savePrice(_ text: String) {
        guard let price = EnergyInput.price(text), price != services.settings.value.energy.pricePerKWh else { return }
        services.settings.value.energy.pricePerKWh = price
        refreshService()
    }

    private func refreshService() {
        Task { await services.energy.refresh() }
    }

    private func runTest() async {
        isTesting = true
        defer { isTesting = false }
        let tester = (services.energy as? LiveEnergyService)
            ?? LiveEnergyService(environment: services.environment, settings: services.settings, schedules: false)
        outcome = await tester.testConnection()
        if services.energy.mode == .live { await services.energy.refresh() }
    }
}

private struct EnedisStep: View {
    @Environment(\.theme) private var theme
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(TotemFont.bodyBold.monospacedDigit())
                .foregroundStyle(theme.colors.accent)
                .frame(width: 18)
            Text(text)
                .foregroundStyle(theme.colors.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
