import SwiftUI

/// Réglages Sport : clé API-Sports (trousseau) et test de connexion compté dans le budget. La F1 n'a pas de clé.
struct SportSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var keyInput = ""
    @State private var hasKey = false
    @State private var outcome: SportTestOutcome?
    @State private var isTesting = false
    @State private var saveError: String?

    var body: some View {
        Form {
            if let warning = serviceWarning {
                Section {
                    Label(warning, systemImage: "exclamationmark.octagon")
                        .foregroundStyle(theme.colors.danger)
                } header: {
                    Text("État")
                }
            }

            Section {
                HStack {
                    Label(hasKey ? "Clé enregistrée" : "Aucune clé", systemImage: hasKey ? "checkmark.seal" : "key")
                        .foregroundStyle(hasKey ? theme.colors.positive : theme.colors.textMuted)
                    Spacer()
                    if hasKey {
                        Button("Effacer", role: .destructive) { saveKey(nil) }
                    }
                }
                HStack {
                    SecureField(hasKey ? "Remplacer la clé" : "Coller la clé", text: $keyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { saveKey(keyInput) }
                    Button("Enregistrer") { saveKey(keyInput) }
                        .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let saveError {
                    Text(saveError).foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text("Clé API-Sports (rugby)")
            } footer: {
                Text("Clé gratuite sur dashboard.api-football.com, pour le rugby ; la Formule 1 n'en a pas besoin.")
            }

            Section {
                Button {
                    Task { await runTest() }
                } label: {
                    HStack {
                        Text("Tester la clé")
                        Spacer()
                        if isTesting { ProgressView() }
                    }
                }
                .disabled(isTesting || !hasKey)
                if let outcome {
                    Label(outcome.message, systemImage: outcome.success ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(outcome.success ? theme.colors.positive : theme.colors.danger)
                }
            } header: {
                Text("Test")
            } footer: {
                Text(testFooter)
            }
        }
        .onAppear(perform: load)
    }

    private var usedToday: Int {
        if let live = services.sport as? LiveSportService { return live.apiSportsUsedToday }
        guard let ledger = storedLedger, ledger.day == ApiSportsBudget.utcDay(services.environment.clock.now) else { return 0 }
        return ledger.used
    }

    private var storedLedger: ApiSportsLedger? {
        services.environment.store.load(ApiSportsLedger.self, key: LiveSportService.ledgerKey)
    }

    private var testFooter: String {
        var text = "Un appel compté dans le budget : \(usedToday) sur \(ApiSportsBudget.usable) aujourd'hui."
        if services.sport.mode == .demo {
            text += " En démo : passer Sport en réel dans Avancé."
        }
        return text
    }

    private var serviceWarning: String? {
        guard services.sport.mode == .live else { return nil }
        switch services.sport.health {
        case .unavailable(let message), .degraded(let message): return message
        default: return nil
        }
    }

    private func load() {
        hasKey = services.environment.secrets.string(for: .apiSportsKey) != nil
    }

    private func saveKey(_ value: String?) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try services.environment.secrets.set(trimmed, for: .apiSportsKey)
            saveError = nil
            keyInput = ""
            hasKey = !(trimmed ?? "").isEmpty
            outcome = nil
            Task { await services.sport.wake() }
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func runTest() async {
        isTesting = true
        defer { isTesting = false }
        let tester = (services.sport as? LiveSportService)
            ?? LiveSportService(environment: services.environment, schedules: false)
        outcome = await tester.testConnection()
    }
}
