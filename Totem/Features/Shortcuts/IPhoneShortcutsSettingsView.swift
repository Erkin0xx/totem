import SwiftUI

/// Réglages, Raccourcis iPhone : lien de partage iCloud de chaque raccourci, son QR code (en grand d'un
/// toucher) et l'envoi de la liste à la PWA de l'iPhone (décision 025).
struct IPhoneShortcutsSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var shownID: IPhoneShortcut.ID?
    @State private var isSending = false
    @State private var feedback: String?

    private var channel: PushChannel { services.settings.value.notifications.channel }

    var body: some View {
        let shortcuts = ShortcutCatalog.resolved(services.settings.value.shortcuts)
        let message = ShortcutPushRules.message(for: shortcuts)
        Form {
            Section {
                Text("Sur l'iPhone, crée le raccourci, puis Partager, « Copier le lien iCloud », et colle le lien ici. Adresse Supabase, clé et jeton passent par les questions d'import : le lien partagé n'en contient aucun (voir docs/raccourcis.md).")
                    .foregroundStyle(theme.colors.textMuted)
            }

            ForEach(shortcuts) { shortcut in
                ShortcutLinkSection(shortcut: shortcut) { shownID = shortcut.id }
            }

            Section {
                Button(isSending ? "Envoi..." : "Envoyer la liste à l'iPhone") {
                    guard let message else { return }
                    Task { await send(message) }
                }
                .disabled(isSending || message == nil || channel != .pwa)
                .frame(minHeight: theme.space.minTouch)
                if let feedback {
                    Text(feedback).foregroundStyle(theme.colors.textMuted)
                }
            } header: {
                Text("PWA de l'iPhone")
            } footer: {
                Text(channel == .pwa
                     ? "Une notification dépose les liens dans la PWA Totem, qui affiche un bouton « Ajouter le raccourci » pour chacun. À refaire après chaque changement de lien."
                     : "Il faut le canal PWA (Réglages, Notifications iPhone) : ntfy ne transmet pas la liste.")
            }
        }
        .fullScreenCover(isPresented: Binding(get: { shownID != nil }, set: { if !$0 { shownID = nil } })) {
            ZStack {
                theme.colors.background.ignoresSafeArea()
                ShortcutQRView(shortcuts: shortcuts.filter { $0.link != nil }, selection: $shownID)
            }
            .environment(\.theme, theme)
            .preferredColorScheme(theme.colorScheme)
            .statusBarHidden()
        }
        .onAppear(perform: showRequestedQR)
    }

    private func send(_ message: PushMessage) async {
        isSending = true
        defer { isSending = false }
        do {
            try await services.notifier.send(message)
            let count = message.shortcuts.count
            let sent = count == 1 ? "1 raccourci envoyé" : "\(count) raccourcis envoyés"
            feedback = services.notifier.mode == .demo ? "Démo : rien ne part vers l'iPhone (\(sent))." : "\(sent) à la PWA de l'iPhone."
        } catch {
            feedback = error.localizedDescription
        }
    }

    private func showRequestedQR() {
        #if DEBUG
        if let id = DebugLaunch.shortcutQR, ShortcutCatalog.resolved(services.settings.value.shortcuts)
            .contains(where: { $0.id == id && $0.link != nil }) {
            shownID = id
        }
        #endif
    }
}

/// Un raccourci : nom, description, QR code s'il a un lien, et le champ du lien.
private struct ShortcutLinkSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let shortcut: IPhoneShortcut
    let showQR: () -> Void
    @State private var text = ""
    @State private var isLoaded = false
    @FocusState private var isEditing: Bool

    var body: some View {
        Section {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(shortcut.name)
                        .font(TotemFont.bodyStrong)
                    Text(shortcut.summary)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 12)
                if let link = shortcut.link {
                    Button(action: showQR) {
                        QRCodeView(payload: link.absoluteString, side: 48)
                    }
                    .buttonStyle(.plain)
                    .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
                    .contentShape(Rectangle())
                    .accessibilityLabel("QR code de \(shortcut.name)")
                    .accessibilityHint("Affiche le QR code en grand.")
                } else {
                    Text("Sans lien")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            .frame(minHeight: theme.space.minTouch)

            TextField(ShortcutLinkRules.example, text: $text)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isEditing)
                .frame(minHeight: theme.space.minTouch)
                .accessibilityLabel("Lien iCloud de \(shortcut.name)")
                .onAppear(perform: load)
                .onChange(of: text) { _, value in
                    services.settings.value.shortcuts.setLink(value, for: shortcut.id)
                }

            if !isEditing, ShortcutLinkRules.parse(text) == .invalid {
                Text(ShortcutLinkRules.invalidMessage)
                    .foregroundStyle(theme.colors.danger)
            }
        }
    }

    /// Une seule fois : une section qui réapparaît au défilement ne doit pas écraser une saisie en cours.
    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        text = shortcut.link?.absoluteString ?? ""
    }
}
