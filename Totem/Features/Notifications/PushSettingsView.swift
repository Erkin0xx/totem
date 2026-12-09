import SwiftUI
import UIKit

/// Notifications iPhone : choix du canal, appairage de la PWA (QR code, texte d'appairage), sujet ntfy de secours,
/// envoi d'essai, raccourci « Éteindre ». Derniers envois et régénération des clés : Réglages, Avancé.
struct PushSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var publicKey: String?
    @State private var stored: StoredPushSubscription?
    @State private var pairingText = ""
    @State private var pairingFeedback: (text: String, isError: Bool)?
    @State private var shortcutName = ""
    @State private var feedback: String?
    @State private var isSending = false

    private var keys: WebPushKeyStore { WebPushKeyStore(secrets: services.environment.secrets) }
    private var channel: PushChannel { services.settings.value.notifications.channel }

    var body: some View {
        let notifier = services.notifier
        Form {
            Section {
                Picker("Canal", selection: channelBinding) {
                    ForEach(PushChannel.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("État", value: notifier.mode == .demo ? "Démo" : notifier.health.summary)
                if let message = notifier.health.message {
                    Text(message).foregroundStyle(theme.colors.textMuted)
                }
            } header: {
                Text("Canal")
            } footer: {
                Text(notifier.mode == .demo
                     ? "En démo, rien ne part vers l'iPhone ; les messages sont listés dans Avancé."
                     : "La PWA passe par le service push d'Apple ; ntfy reste en secours.")
            }

            switch channel {
            case .pwa: pwaSections
            case .ntfy: NtfyTopicSection(onSaved: services.rebuildNotifier)
            }

            Section {
                Button(isSending ? "Envoi..." : "Envoyer un test") {
                    Task { await sendTest() }
                }
                .disabled(isSending)
                if let feedback {
                    Text(feedback).foregroundStyle(theme.colors.textMuted)
                }
            } header: {
                Text("Essai")
            }

            Section {
                TextField(ScreensSettings.defaultAllOffShortcutName, text: $shortcutName)
                    .autocorrectionDisabled()
                    .onChange(of: shortcutName) { _, name in
                        services.settings.value.screens.allOffShortcutName = name.nonEmptyTrimmed ?? ScreensSettings.defaultAllOffShortcutName
                    }
            } header: {
                Text("Bouton « Éteindre » des lampes oubliées")
            } footer: {
                Text("Nom exact du raccourci iPhone ouvert par ce bouton, quand la PWA ne peut pas éteindre elle-même.")
            }
        }
        .onAppear(perform: load)
        .onChange(of: notifier.health) { _, _ in stored = keys.subscription() }
    }

    // MARK: PWA

    @ViewBuilder
    private var pwaSections: some View {
        Section {
            if let publicKey {
                let link = PushPairingLink.url(publicKey: publicKey).absoluteString
                HStack(alignment: .top, spacing: 24) {
                    QRCodeView(payload: link, side: 200, label: "QR code de la PWA Totem")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("1. Scanne ce QR code avec l'appareil photo de l'iPhone.")
                        Text("2. Dans Safari : Partager, puis « Sur l'écran d'accueil ».")
                        Text("3. Ouvre Totem depuis l'écran d'accueil et touche « Activer les notifications ».")
                        Text("4. Touche « Copier » dans la PWA, puis colle le texte ci-dessous.")
                        Text(link)
                            .font(.caption.monospaced())
                            .foregroundStyle(theme.colors.textMuted)
                            .textSelection(.enabled)
                            .lineLimit(3)
                        Button("Copier le lien") {
                            UIPasteboard.general.string = link
                            pairingFeedback = ("Lien copié.", false)
                        }
                        // Sans ce style, toucher n'importe où dans la ligne (QR compris) copierait le lien.
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                    }
                    .font(TotemFont.body)
                }
                .padding(.vertical, 8)
            } else {
                Text("Clé de l'iPad indisponible : le trousseau a refusé de l'enregistrer.")
                    .foregroundStyle(theme.colors.danger)
            }
        } header: {
            Text("Installer la PWA sur l'iPhone")
        } footer: {
            Text("Le lien ne porte que la clé publique de l'iPad, jamais envoyée au serveur.")
        }

        Section {
            TextField("totem-push:v1:...", text: $pairingText, axis: .vertical)
                .lineLimit(2...5)
                .font(.caption.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            // Bouton système : coller sans l'alerte d'autorisation du presse-papiers d'iPadOS.
            PasteButton(payloadType: String.self) { strings in
                let text = strings.first ?? ""
                Task { @MainActor in pairingText = text }
            }
            Button("Enregistrer l'appairage") { pair() }
                .disabled(pairingText.nonEmptyTrimmed == nil)
            if let pairingFeedback {
                Text(pairingFeedback.text)
                    .foregroundStyle(pairingFeedback.isError ? theme.colors.danger : theme.colors.textMuted)
            }
        } header: {
            Text("Texte d'appairage")
        } footer: {
            Text("Copié dans la PWA, il arrive par le presse-papiers universel ou AirDrop, et reste dans le trousseau.")
        }

        Section {
            LabeledContent("iPhone", value: subscriptionStatus)
            if let stored {
                LabeledContent("Service push", value: stored.subscription.endpoint.host ?? "?")
                if stored.expiredAt != nil {
                    Text("Abonnement expiré : réactive les notifications dans la PWA, puis recolle le texte d'appairage.")
                        .foregroundStyle(theme.colors.warning)
                }
            }
        } header: {
            Text("Abonnement")
        }
    }

    private var channelBinding: Binding<PushChannel> {
        Binding(
            get: { services.settings.value.notifications.channel },
            set: { channel in
                guard channel != services.settings.value.notifications.channel else { return }
                services.settings.value.notifications.channel = channel
                services.rebuildNotifier()
            }
        )
    }

    private var subscriptionStatus: String {
        guard let stored else { return "Non appairé" }
        let format = FrenchFormat(time: services.environment.time)
        if let expired = stored.expiredAt {
            return "Expiré le \(format.dayMonth(expired)) à \(format.clock(expired))"
        }
        return "Appairé le \(format.dayMonth(stored.pairedAt)) à \(format.clock(stored.pairedAt))"
    }

    private func load() {
        shortcutName = services.settings.value.screens.allOffShortcutName
        do {
            publicKey = VAPID.publicKey(of: try keys.ensureVAPIDKey())
        } catch {
            publicKey = nil
            Log.notifications.error("Clé VAPID non créée : \(error.localizedDescription, privacy: .public)")
        }
        stored = keys.subscription()
    }

    private func pair() {
        do {
            let subscription = try PushPairing.parse(pairingText, serverKey: publicKey)
            try keys.pair(subscription, at: services.environment.clock.now)
            services.rebuildNotifier()
            stored = keys.subscription()
            pairingText = ""
            pairingFeedback = ("iPhone appairé. Envoie un test pour vérifier.", false)
        } catch {
            pairingFeedback = (error.localizedDescription, true)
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

/// Sujet ntfy de secours, rangé dans le trousseau.
private struct NtfyTopicSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let onSaved: () -> Void
    @State private var topic = ""
    @State private var feedback: String?

    var body: some View {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        Section {
            TextField("Sujet ntfy", text: $topic)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            Button("Générer un sujet aléatoire") {
                topic = NtfyTopic.generate()
            }
            Button("Enregistrer le sujet") { save() }
                .disabled(trimmed == storedTopic || (!trimmed.isEmpty && !NtfyTopic.isValid(trimmed)))
            if !trimmed.isEmpty && !NtfyTopic.isValid(trimmed) {
                Text(NtfyError.invalidTopic.localizedDescription).foregroundStyle(theme.colors.danger)
            } else if !trimmed.isEmpty && NtfyTopic.isWeak(trimmed) {
                Text("Sujet court : quiconque le devine lit tes notifications. Préfère un sujet aléatoire.")
                    .foregroundStyle(theme.colors.warning)
            }
            if let feedback {
                Text(feedback).foregroundStyle(theme.colors.textMuted)
            }
        } header: {
            Text("Sujet ntfy")
        } footer: {
            Text("Dans ntfy sur l'iPhone, abonne-toi à ce sujet exact ; il sert de mot de passe.")
        }
        .onAppear { topic = storedTopic }
    }

    private var storedTopic: String {
        services.environment.secrets.string(for: .ntfyTopic) ?? ""
    }

    private func save() {
        do {
            try services.environment.secrets.set(topic.trimmingCharacters(in: .whitespacesAndNewlines), for: .ntfyTopic)
            onSaved()
            topic = storedTopic
            feedback = topic.isEmpty ? "Sujet effacé." : "Sujet enregistré dans le trousseau."
        } catch {
            feedback = error.localizedDescription
        }
    }
}

/// Régénération des clés VAPID (Réglages, Avancé) : rare, et elle oblige à appairer l'iPhone de nouveau.
struct PushKeysRegenerationSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var isConfirming = false
    @State private var feedback: (text: String, isError: Bool)?

    var body: some View {
        Section {
            Button("Régénérer les clés de notification", role: .destructive) { isConfirming = true }
        } footer: {
            if let feedback {
                Text(feedback.text).foregroundStyle(feedback.isError ? theme.colors.danger : theme.colors.textMuted)
            } else {
                Text("La clé privée ne quitte pas l'iPad. La changer coupe l'iPhone appairé.")
            }
        }
        .confirmationDialog("Régénérer les clés ?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Régénérer", role: .destructive) { regenerate() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("L'iPhone appairé ne recevra plus rien : il faudra rescanner le QR code et recoller le texte d'appairage.")
        }
        .onHomeReturnOrCover { isConfirming = false }
    }

    private func regenerate() {
        do {
            _ = try WebPushKeyStore(secrets: services.environment.secrets).regenerateVAPIDKey()
            services.rebuildNotifier()
            feedback = ("Nouvelles clés : appaire de nouveau l'iPhone dans iPhone, Notifications.", false)
        } catch {
            feedback = (error.localizedDescription, true)
        }
    }
}

/// Derniers messages envoyés à l'iPhone (Réglages, Avancé). En démo, rien ne part : ils ne sont que listés ici.
struct SentMessagesView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let messages = services.notifier.recentMessages
        Form {
            Section {
                if messages.isEmpty {
                    Text("Aucun envoi pour l'instant.").foregroundStyle(theme.colors.textMuted)
                }
                ForEach(Array(messages.prefix(20).enumerated()), id: \.offset) { _, message in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.title).font(TotemFont.bodyBold)
                        Text(message.body)
                            .font(.footnote)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(3)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Derniers envois")
            } footer: {
                if services.notifier.mode == .demo {
                    Text("En démo, rien ne part vers l'iPhone.")
                }
            }
        }
    }
}
