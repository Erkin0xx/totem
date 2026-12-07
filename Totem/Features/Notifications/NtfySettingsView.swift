import SwiftUI

/// Sujet ntfy (trousseau), envoi d'essai, nom du raccourci « Éteindre », derniers envois.
struct NtfySettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var topic = ""
    @State private var shortcutName = ""
    @State private var feedback: String?
    @State private var isSending = false

    var body: some View {
        let notifier = services.notifier
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        Form {
            Section {
                LabeledContent("Mode", value: notifier.mode.label)
                LabeledContent("État", value: notifier.mode == .demo ? "Démo" : notifier.health.summary)
                if let message = notifier.health.message {
                    Text(message).foregroundStyle(theme.colors.textMuted)
                }
            } header: {
                Text("État")
            } footer: {
                if notifier.mode == .demo {
                    Text("En Démo, rien ne part vers l'iPhone : les messages restent listés plus bas.")
                }
            }

            Section {
                TextField("Sujet ntfy", text: $topic)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .frame(minHeight: 44)
                Button("Générer un sujet aléatoire") {
                    topic = NtfyTopic.generate()
                }
                .frame(minHeight: 44)
                Button("Enregistrer le sujet") { saveTopic() }
                    .disabled(trimmed == storedTopic || (!trimmed.isEmpty && !NtfyTopic.isValid(trimmed)))
                    .frame(minHeight: 44)
                if !trimmed.isEmpty && !NtfyTopic.isValid(trimmed) {
                    Text(NtfyError.invalidTopic.localizedDescription).foregroundStyle(theme.colors.danger)
                } else if !trimmed.isEmpty && NtfyTopic.isWeak(trimmed) {
                    Text("Sujet court : quiconque le devine lit tes notifications. Préfère un sujet aléatoire.")
                        .foregroundStyle(theme.colors.warning)
                }
            } header: {
                Text("Sujet")
            } footer: {
                Text("Dans l'app ntfy de l'iPhone : « + », serveur ntfy.sh, puis ce sujet exact. Le sujet sert de mot de passe : il reste dans le trousseau de l'iPad.")
            }

            Section {
                Button(isSending ? "Envoi..." : "Envoyer un test") {
                    Task { await sendTest() }
                }
                .disabled(isSending)
                .frame(minHeight: 44)
                if let feedback {
                    Text(feedback).foregroundStyle(theme.colors.textMuted)
                }
            }

            Section {
                TextField(ScreensSettings.defaultAllOffShortcutName, text: $shortcutName)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                    .onChange(of: shortcutName) { _, name in
                        services.settings.value.screens.allOffShortcutName = name.nonEmptyTrimmed ?? ScreensSettings.defaultAllOffShortcutName
                    }
            } header: {
                Text("Bouton « Éteindre » des lampes oubliées")
            } footer: {
                Text("Nom exact du raccourci iPhone qui appelle request_all_off (voir docs/raccourcis.md). Aucun jeton ne passe par ntfy : le bouton ouvre seulement ce raccourci.")
            }

            if !notifier.recentMessages.isEmpty {
                Section("Derniers envois") {
                    ForEach(Array(notifier.recentMessages.prefix(10).enumerated()), id: \.offset) { _, message in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(message.title).font(TotemFont.bodyBold)
                            Text(message.body)
                                .font(TotemFont.status)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(3)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .onAppear(perform: load)
    }

    private var storedTopic: String {
        services.environment.secrets.string(for: .ntfyTopic) ?? ""
    }

    private func load() {
        topic = storedTopic
        shortcutName = services.settings.value.screens.allOffShortcutName
    }

    private func saveTopic() {
        do {
            try services.environment.secrets.set(topic.trimmingCharacters(in: .whitespacesAndNewlines), for: .ntfyTopic)
            services.notifier.reloadConfiguration()
            topic = storedTopic
            feedback = topic.isEmpty ? "Sujet effacé." : "Sujet enregistré dans le trousseau."
        } catch {
            feedback = error.localizedDescription
        }
    }

    private func sendTest() async {
        isSending = true
        defer { isSending = false }
        let message = NotificationMessages.test(sentAt: services.environment.clock.now,
                                                format: FrenchFormat(time: services.environment.time))
        do {
            try await services.notifier.send(message)
            feedback = services.notifier.mode == .demo ? "Message de démo enregistré, rien n'est parti." : "Envoyé. Vérifie l'iPhone."
        } catch {
            feedback = error.localizedDescription
        }
    }
}
