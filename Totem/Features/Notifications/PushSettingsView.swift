import SwiftUI
import UIKit

/// Notifications iPhone : choix du canal, appairage de la PWA (QR code, texte d'appairage, clés),
/// sujet ntfy de secours, envoi d'essai, raccourci « Éteindre », derniers envois.
struct PushSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var publicKey: String?
    @State private var stored: StoredPushSubscription?
    @State private var pairingText = ""
    @State private var pairingFeedback: (text: String, isError: Bool)?
    @State private var isConfirmingRegeneration = false
    @State private var shortcutName = ""
    @State private var feedback: String?
    @State private var isSending = false

    private var keys: WebPushKeyStore { WebPushKeyStore(secrets: services.environment.secrets) }
    private var channel: PushChannel { services.settings.value.notifications.channel }

    var body: some View {
        let notifier = services.notifier
        Form {
            Section {
                LabeledContent("Mode", value: notifier.mode.label)
                LabeledContent("Canal", value: channel.label)
                LabeledContent("État", value: notifier.mode == .demo ? "Démo" : notifier.health.summary)
                if let message = notifier.health.message {
                    Text(message).foregroundStyle(theme.colors.textMuted)
                }
            } header: {
                Text("État")
            } footer: {
                if notifier.mode == .demo {
                    Text("En Démo, rien ne part vers l'iPhone : les messages restent listés plus bas. L'appairage, lui, est bien enregistré.")
                }
            }

            Section {
                Picker("Canal", selection: channelBinding) {
                    ForEach(PushChannel.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            } header: {
                Text("Canal")
            } footer: {
                Text("La PWA reçoit les notifications par le service push d'Apple, sans service tiers. ntfy reste disponible en secours.")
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
                Text("Nom exact du raccourci iPhone qui appelle request_all_off (voir docs/raccourcis.md). Si la PWA a ses réglages Supabase, elle appelle la RPC elle-même ; sinon elle ouvre ce raccourci. Aucun jeton ne quitte l'iPhone.")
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
        .onChange(of: notifier.health) { _, _ in stored = keys.subscription() }
        .confirmationDialog("Régénérer les clés ?", isPresented: $isConfirmingRegeneration, titleVisibility: .visible) {
            Button("Régénérer", role: .destructive) { regenerate() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("L'iPhone appairé ne recevra plus rien : il faudra rescanner le QR code, réactiver les notifications dans la PWA et recoller le texte d'appairage.")
        }
        .onHomeReturnOrCover { isConfirmingRegeneration = false }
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
            Text("Le lien ne contient que la clé publique de l'iPad, dans la partie de l'adresse que le navigateur n'envoie jamais au serveur.")
        }

        Section {
            TextField("totem-push:v1:...", text: $pairingText, axis: .vertical)
                .lineLimit(2...5)
                .font(.caption.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
            // Bouton système : coller sans l'alerte d'autorisation du presse-papiers d'iPadOS.
            PasteButton(payloadType: String.self) { strings in
                let text = strings.first ?? ""
                Task { @MainActor in pairingText = text }
            }
            .frame(minHeight: 44)
            Button("Enregistrer l'appairage") { pair() }
                .disabled(pairingText.nonEmptyTrimmed == nil)
                .frame(minHeight: 44)
            if let pairingFeedback {
                Text(pairingFeedback.text)
                    .foregroundStyle(pairingFeedback.isError ? theme.colors.danger : theme.colors.textMuted)
            }
        } header: {
            Text("Texte d'appairage")
        } footer: {
            Text("Copié dans la PWA, il arrive ici par le presse-papiers universel ou par AirDrop. Il reste dans le trousseau de l'iPad.")
        }

        Section {
            LabeledContent("iPhone", value: subscriptionStatus)
            if let stored {
                LabeledContent("Service push", value: stored.subscription.endpoint.host ?? "?")
                if stored.expiredAt != nil {
                    Text("Apple ne reconnaît plus cet abonnement : réactive les notifications dans la PWA, puis recolle le texte d'appairage.")
                        .foregroundStyle(theme.colors.warning)
                }
            }
            Button("Régénérer les clés", role: .destructive) { isConfirmingRegeneration = true }
                .frame(minHeight: 44)
        } header: {
            Text("Abonnement")
        } footer: {
            Text("La clé privée VAPID est née sur l'iPad et n'en sort pas. La régénérer invalide l'appairage en cours.")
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

    private func regenerate() {
        do {
            publicKey = VAPID.publicKey(of: try keys.regenerateVAPIDKey())
            services.rebuildNotifier()
            stored = keys.subscription()
            pairingFeedback = ("Nouvelles clés : rescanne le QR code avec l'iPhone.", false)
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
                .frame(minHeight: 44)
            Button("Générer un sujet aléatoire") {
                topic = NtfyTopic.generate()
            }
            .frame(minHeight: 44)
            Button("Enregistrer le sujet") { save() }
                .disabled(trimmed == storedTopic || (!trimmed.isEmpty && !NtfyTopic.isValid(trimmed)))
                .frame(minHeight: 44)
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
            Text("Dans l'app ntfy de l'iPhone : « + », serveur ntfy.sh, puis ce sujet exact. Le sujet sert de mot de passe : il reste dans le trousseau de l'iPad.")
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
