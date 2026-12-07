import SwiftUI

/// URL, clé publishable, connexion par e-mail et mot de passe, état, commandes de Claude.
/// Le mot de passe ne vit que dans ce champ le temps de la connexion ; la session est rangée
/// dans le trousseau par supabase-swift.
struct SupabaseSettingsView: View {
    @Environment(AppServices.self) private var services
    @State private var projectURL = ""
    @State private var publishableKey = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false

    var body: some View {
        let supabase = services.supabase
        let mode = services.effectiveMode(for: .supabase)
        let backend = (supabase.auth as? LiveSupabaseAuthService)?.backend
        Form {
            Section {
                LabeledContent("Mode", value: mode.label)
                LabeledContent("État", value: stateText(supabase.auth.state))
                if mode == .live {
                    LabeledContent("Temps réel", value: backend?.isRealtimeConnected == true ? "Connecté" : "Coupé")
                    if let lastSync = backend?.lastSyncAt {
                        LabeledContent("Dernière synchronisation", value: FrenchFormat(time: services.environment.time).clock(lastSync))
                    }
                }
                if let message = supabase.auth.health.message {
                    Text(message).foregroundStyle(.secondary)
                }
                if mode == .demo {
                    Button("Passer Supabase en Réel") {
                        Task { await services.setMode(.live, for: .supabase) }
                    }
                }
            } header: {
                Text("État")
            } footer: {
                if mode == .demo {
                    Text("En Démo, recettes, courses, messages, commandes et présence sont factices et restent sur l'iPad.")
                }
            }

            Section {
                TextField("https://<projet>.supabase.co", text: $projectURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                TextField("Clé publishable (sb_publishable_...)", text: $publishableKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .frame(minHeight: 44)
                Button("Enregistrer le projet") {
                    Task { await saveProject() }
                }
                .disabled(isWorking || !isProjectDirty)
            } header: {
                Text("Projet")
            } footer: {
                Text("URL et clé publishable se trouvent dans Supabase, Project Settings > API Keys. Jamais la clé secrète : elle contournerait la RLS.")
            }

            Section {
                TextField("E-mail", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                SecureField("Mot de passe", text: $password)
                    .textContentType(.password)
                    .frame(minHeight: 44)
                Button("Se connecter") {
                    Task { await signIn() }
                }
                .disabled(isWorking || email.nonEmptyTrimmed == nil || password.isEmpty || mode == .demo)
                if case .signedIn = supabase.auth.state {
                    Button("Se déconnecter", role: .destructive) {
                        Task { await supabase.auth.signOut() }
                    }
                }
            } header: {
                Text("Compte")
            } footer: {
                Text("Le mot de passe n'est pas enregistré par Totem : seule la session, renouvelée automatiquement, est gardée dans le trousseau de l'iPad.")
            }

            CommandsSection()

            Section("À créer dans Supabase") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Un projet, puis appliquer supabase/migrations/0001_init.sql dans l'éditeur SQL.")
                    Text("2. Auth : fournisseur e-mail activé, inscriptions désactivées, puis un utilisateur pour ce compte.")
                    Text("3. Ajouter cet utilisateur à la table members (requête en tête de la migration).")
                    Text("4. Pour les raccourcis iPhone : un jeton par usage dans device_tokens, seule son empreinte sha256 en base.")
                    Text("5. Revenir ici : URL, clé publishable, e-mail et mot de passe.")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: load)
    }

    private var isProjectDirty: Bool {
        let current = services.settings.value.supabase
        return projectURL.trimmingCharacters(in: .whitespaces) != current.projectURL
            || publishableKey.trimmingCharacters(in: .whitespaces) != current.publishableKey
    }

    private func load() {
        let current = services.settings.value.supabase
        projectURL = current.projectURL
        publishableKey = current.publishableKey
        email = current.email
    }

    private func saveProject() async {
        isWorking = true
        defer { isWorking = false }
        services.settings.value.supabase.projectURL = projectURL.trimmingCharacters(in: .whitespaces)
        services.settings.value.supabase.publishableKey = publishableKey.trimmingCharacters(in: .whitespaces)
        if services.effectiveMode(for: .supabase) == .live {
            await services.rebuild(.supabase)
        }
    }

    private func signIn() async {
        isWorking = true
        defer { isWorking = false }
        if isProjectDirty { await saveProject() }
        services.settings.value.supabase.email = email.trimmingCharacters(in: .whitespaces)
        await services.supabase.auth.signIn(email: email, password: password)
        if case .signedIn = services.supabase.auth.state { password = "" }
    }

    private func stateText(_ state: AuthState) -> String {
        switch state {
        case .notConfigured: "Projet à configurer"
        case .signedOut: "Déconnecté"
        case .signingIn: "Connexion en cours"
        case .signedIn(let email): "Connecté : \(email)"
        case .failed(let message): message
        }
    }
}

/// Dernières commandes de Claude et, en Démo, des commandes d'essai pour voir le `CommandRunner` travailler.
private struct CommandsSection: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let commands = services.supabase.commands
        Section {
            if commands.recentCommands.isEmpty {
                Text("Aucune commande reçue.").foregroundStyle(.secondary)
            }
            ForEach(commands.recentCommands) { command in
                RecentCommandRow(command: command)
            }
            if let demo = commands as? DemoCommandsService {
                DemoCommandButtons(demo: demo)
            }
        } header: {
            Text("Commandes de Claude")
        } footer: {
            Text("Claude écrit dans la table commands ; Totem n'exécute que la liste blanche décrite dans docs/commandes-claude.md, et refuse une commande de plus de 10 minutes.")
        }
    }
}

private struct RecentCommandRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let command: RemoteCommand

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(command.action).font(.body.monospaced())
                if !command.params.isEmpty {
                    Text(paramsText).font(.footnote.monospaced()).foregroundStyle(.secondary)
                }
                if let result = command.result {
                    Text(result).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(command.status.label)
                Text(FrenchFormat(time: services.environment.time).clock(command.createdAt))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch command.status {
        case .pending: theme.colors.textMuted
        case .done: theme.colors.positive
        case .rejected, .expired: theme.colors.warning
        case .failed: theme.colors.danger
        }
    }

    private var paramsText: String {
        command.params.keys.sorted().map { key in
            let value = command.params[key]
            let text: String = switch value {
            case .string(let string)?: "\"\(string)\""
            case .number(let number)?: Int(exactly: number).map(String.init) ?? String(number)
            case .bool(let flag)?: flag ? "true" : "false"
            default: "..."
            }
            return "\(key): \(text)"
        }.joined(separator: ", ")
    }
}

private struct DemoCommandButtons: View {
    @Environment(AppServices.self) private var services
    let demo: DemoCommandsService

    private struct Sample: Identifiable {
        let id: String
        let action: String
        var params: [String: JSONValue] = [:]
        var age: TimeInterval = 0
    }

    private let samples = [
        Sample(id: "Tout éteindre", action: "all.off"),
        Sample(id: "Scène Cinéma au salon", action: "scene.activate", params: ["scene": .string("Cinéma"), "room": .string("Salon")]),
        Sample(id: "Cuisine à 30 %", action: "room.set", params: ["room": .string("Cuisine"), "brightness": .number(30)]),
        Sample(id: "Musique en pause", action: "music.pause"),
        Sample(id: "Pièce inconnue (échec)", action: "room.set", params: ["room": .string("Garage"), "on": .bool(true)]),
        Sample(id: "Action interdite (refus)", action: "door.open"),
        Sample(id: "Commande de 15 min (expirée)", action: "all.off", age: 15 * 60),
    ]

    var body: some View {
        ForEach(samples) { sample in
            Button("Essai : \(sample.id)") {
                demo.submit(RemoteCommand(id: UUID(), action: sample.action, params: sample.params, status: .pending, result: nil,
                                          source: "totem", createdAt: services.environment.clock.now.addingTimeInterval(-sample.age)))
            }
            .frame(minHeight: 44)
        }
    }
}

/// État de présence, derniers événements, et simulation en Démo.
struct PresenceSettingsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let presence = services.supabase.presence
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        Form {
            Section {
                LabeledContent("État", value: presence.state.label)
                LabeledContent("Source", value: presence.mode.label)
                if let message = presence.health.message {
                    Text(message).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Une arrivée alors que la maison est déjà occupée est ignorée, comme un départ alors qu'elle est vide.")
            }
            Section("Derniers événements") {
                if presence.recentEvents.isEmpty {
                    Text("Aucun événement reçu.").foregroundStyle(.secondary)
                }
                ForEach(presence.recentEvents) { event in
                    HStack {
                        Image(systemName: event.kind == .arrive ? "figure.walk.arrival" : "figure.walk.departure")
                            .frame(width: 28)
                            .accessibilityHidden(true)
                        Text(event.kind.label)
                        Text(event.source.label).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(format.relativeDay(event.createdAt, now: now)) \(format.clock(event.createdAt))")
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
            if let simulator = presence as? any PresenceSimulating {
                Section("Simuler la présence") {
                    Button("Simuler une arrivée") { Task { await simulator.simulate(.arrive) } }
                        .frame(minHeight: 44)
                    Button("Simuler un départ") { Task { await simulator.simulate(.leave) } }
                        .frame(minHeight: 44)
                }
            }
            Section("Raccourcis iPhone") {
                Text("L'iPhone signale arrivée et départ en appelant la fonction record_presence de Supabase avec la clé publishable et un jeton dédié (kind : arrive ou leave ; source : wifi, location ou carplay). Deux signaux identiques à moins de 60 s d'écart n'en font qu'un.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
