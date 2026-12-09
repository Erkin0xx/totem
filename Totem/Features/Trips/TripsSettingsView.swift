import SwiftUI

/// Réglages Trajets : clé Tisséo (trousseau) et test, un ou deux arrêts avec leurs lignes et
/// directions, cadence de rafraîchissement, et le lien vers les destinations Waze.
struct TripsSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var keyInput = ""
    @State private var hasKey = false
    @State private var saveError: String?
    @State private var outcome: TransitTestOutcome?
    @State private var isTesting = false
    @State private var searchText = ""
    @State private var results: [TransitStop] = []
    @State private var searchError: String?
    @State private var isSearching = false

    var body: some View {
        let stops = services.settings.value.trips.stops
        Form {
            if let warning = serviceWarning {
                Section {
                    Label(warning, systemImage: "exclamationmark.octagon")
                        .foregroundStyle(theme.colors.danger)
                } header: {
                    Text("État")
                }
            }

            keySection

            Section {
                if stops.isEmpty {
                    Text(services.transit.mode == .demo
                         ? "Aucun arrêt : la démo montre Arènes."
                         : "Aucun arrêt : la page Trajets et la carte d'accueil restent vides.")
                        .foregroundStyle(theme.colors.textMuted)
                }
                ForEach(Array(stops.enumerated()), id: \.element.id) { index, choice in
                    NavigationLink {
                        TransitRoutesView(stop: choice.stop)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(choice.stop.name + (index == 0 ? " (accueil)" : ""))
                            Text(routesSummary(choice))
                                .font(.footnote)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                }
                .onDelete { offsets in
                    services.settings.value.trips.stops.remove(atOffsets: offsets)
                    refreshService()
                }
                .onMove { source, target in
                    services.settings.value.trips.stops.move(fromOffsets: source, toOffset: target)
                    refreshService()
                }
            } header: {
                HStack {
                    Text("Arrêts suivis")
                    Spacer()
                    if stops.count > 1 { EditButton() }
                }
            } footer: {
                Text("Deux arrêts au plus, le premier sur l'accueil. Toucher un arrêt pour choisir ses lignes.")
            }

            if TransitSettingsRules.canAddStop(stops) {
                searchSection(stops: stops)
            }

            Section {
                Stepper(value: refreshBinding, in: TransitPolicy.refreshRange, step: 5) {
                    Text("Toutes les \(services.settings.value.trips.refreshSeconds) s")
                        .monospacedDigit()
                }
            } header: {
                Text("Rafraîchissement")
            } footer: {
                Text("Seulement quand la page Trajets ou la carte d'accueil est à l'écran.")
            }

            Section {
                SettingsLink(subpage: .waze, value: "\(services.settings.value.screens.wazeDestinations.count)")
            } header: {
                Text("Voiture")
            }
        }
        .onAppear { hasKey = services.environment.secrets.string(for: .tisseoKey) != nil }
    }

    // MARK: Clé

    private var keySection: some View {
        Group {
            Section {
                HStack {
                    Label(hasKey ? "Clé enregistrée" : "Aucune clé", systemImage: hasKey ? "checkmark.seal" : "key")
                        .foregroundStyle(hasKey ? theme.colors.positive : theme.colors.textMuted)
                    Spacer()
                    if hasKey {
                        Button("Effacer", role: .destructive) { saveKey(nil) }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    SecureField(hasKey ? "Remplacer la clé" : "Coller la clé", text: $keyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { saveKey(keyInput) }
                    // Sans ce style, toucher le champ déclencherait le bouton de la même ligne.
                    Button("Enregistrer") { saveKey(keyInput) }
                        .buttonStyle(.borderless)
                        .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let saveError {
                    Text(saveError).foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text("Clé Tisséo")
            } footer: {
                Text("À demander par mail à opendata@tisseo.fr. Rangée dans le trousseau, jamais réaffichée.")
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
                .disabled(isTesting || (!hasKey && services.transit.mode == .live))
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
    }

    // MARK: Recherche

    private func searchSection(stops: [TransitStopChoice]) -> some View {
        Section {
            HStack {
                TextField("Nom de l'arrêt (Jean Jaurès, Arènes...)", text: $searchText)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                Button("Chercher") { Task { await search() } }
                    .buttonStyle(.borderless)
                    .disabled(TransitSettingsRules.searchTerm(searchText) == nil || isSearching)
                if isSearching { ProgressView() }
            }
            if let searchError {
                Text(searchError).foregroundStyle(theme.colors.danger)
            }
            ForEach(results) { stop in
                let already = stops.contains { $0.stop.id == stop.id }
                Button {
                    add(stop)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stop.name).foregroundStyle(theme.colors.text)
                            if !stop.cityName.isEmpty {
                                Text(stop.cityName.capitalized).font(.footnote).foregroundStyle(theme.colors.textMuted)
                            }
                        }
                        Spacer()
                        Image(systemName: already ? "checkmark" : "plus.circle")
                            .foregroundStyle(already ? theme.colors.positive : theme.colors.accent)
                    }
                }
                .disabled(already)
            }
        } header: {
            Text("Ajouter un arrêt")
        } footer: {
            Text("Trois lettres au moins. Chaque recherche compte dans la limite d'appels du jour.")
        }
    }

    private func search() async {
        guard TransitSettingsRules.searchTerm(searchText) != nil else {
            searchError = TisseoError.searchTooShort.message
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            results = try await services.transit.searchStops(searchText)
            searchError = results.isEmpty ? "Aucun arrêt trouvé." : nil
        } catch {
            results = []
            searchError = error.message
        }
    }

    private func add(_ stop: TransitStop) {
        let before = services.settings.value.trips.stops
        let after = TransitSettingsRules.adding(stop, to: before, allowsDemo: services.transit.mode == .demo)
        guard after != before else { return }
        services.settings.value.trips.stops = after
        results = []
        searchText = ""
        searchError = nil
        refreshService()
    }

    // MARK: Divers

    private var refreshBinding: Binding<Int> {
        Binding(
            get: { services.settings.value.trips.refreshSeconds },
            set: { services.settings.value.trips.refreshSeconds = TransitSettingsRules.clampedRefresh($0) }
        )
    }

    private func routesSummary(_ choice: TransitStopChoice) -> String {
        guard !choice.routes.isEmpty else { return "Toutes les lignes et directions" }
        return choice.routes.map { "\($0.line.shortName) vers \($0.destinationName)" }.joined(separator: ", ")
    }

    private var testFooter: String {
        var text = "Un vrai appel à Tisséo."
        if let live = services.transit as? LiveTransitService {
            text += " \(live.requestsToday) appels aujourd'hui sur \(TransitPolicy.dailyRequestCap) au plus."
        } else {
            text += " En démo : passer Trajets en réel dans Avancé pour utiliser la clé."
        }
        return text
    }

    private var serviceWarning: String? {
        guard services.transit.mode == .live else { return nil }
        switch services.transit.health {
        case .unavailable(let message), .degraded(let message): return message
        default: return nil
        }
    }

    private func saveKey(_ value: String?) {
        var key: String?
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let normalized = TransitSettingsRules.normalizedKey(value) else {
                saveError = "Clé illisible : coller la clé reçue de Tisséo, sans espace."
                return
            }
            key = normalized
        }
        do {
            try services.environment.secrets.set(key, for: .tisseoKey)
            saveError = nil
            keyInput = ""
            hasKey = key != nil
            outcome = nil
            refreshService()
        } catch {
            saveError = error.localizedDescription
        }
    }

    /// Sans réseau : seul le bouton Tester appelle Tisséo depuis les Réglages.
    private func refreshService() {
        services.transit.reconfigure()
    }

    private func runTest() async {
        isTesting = true
        defer { isTesting = false }
        let tester = services.transit.mode == .live
            ? services.transit
            : LiveTransitService(environment: services.environment, settings: services.settings)
        outcome = await tester.testConnection()
        if services.transit.mode == .live { services.transit.reconfigure() }
    }
}

/// Lignes et directions d'un arrêt : aucune coche, tout s'affiche.
private struct TransitRoutesView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let stop: TransitStop
    @State private var routes: [TransitRoute] = []
    @State private var error: String?
    @State private var isLoading = false

    var body: some View {
        let chosen = services.settings.value.trips.stops.first { $0.stop.id == stop.id }?.routes ?? []
        Form {
            Section {
                if isLoading { ProgressView() }
                if let error {
                    Text(error).foregroundStyle(theme.colors.danger)
                }
                // Les couples déjà cochés restent listés même si Tisséo ne les renvoie pas ce jour-là.
                let all = routes + chosen.filter { route in !routes.contains { $0.id == route.id } }
                ForEach(all) { route in
                    Button {
                        services.settings.value.trips.stops = TransitSettingsRules.toggling(
                            route, at: stop.id, in: services.settings.value.trips.stops)
                        services.transit.reconfigure()
                    } label: {
                        HStack(spacing: 12) {
                            TransitLineBadge(line: route.line, size: 30)
                            Text("vers \(route.destinationName)").foregroundStyle(theme.colors.text)
                            Spacer()
                            if chosen.contains(where: { $0.id == route.id }) {
                                Image(systemName: "checkmark").foregroundStyle(theme.colors.accent)
                            }
                        }
                    }
                }
            } header: {
                Text("Lignes et directions")
            } footer: {
                Text("Aucune coche : toutes les lignes et directions de l'arrêt s'affichent.")
            }
        }
        .navigationTitle(stop.name)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            routes = try await services.transit.routes(at: stop)
            error = routes.isEmpty ? "Aucun passage trouvé à cet arrêt." : nil
        } catch {
            self.error = error.message
        }
    }
}
