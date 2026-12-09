import SwiftUI

/// Réglages, Invités : activation, code de sortie à 4 chiffres, Wi-Fi montré aux invités, scènes et infos
/// pratiques. C'est d'ici qu'Erki passe en mode Invité ; on en sort par l'engrenage de l'écran Invité.
struct GuestModeSettingsView: View {
    /// Endroit demandé à l'ouverture : le code de sortie prend le clavier, le Wi-Fi est amené en haut.
    var target: SettingsTarget?

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var exitCode = ""
    @State private var infoText = ""
    @State private var codeFeedback: String?
    @FocusState private var focusesCode: Bool

    var body: some View {
        let hasCode = GuestRules.activation(exitCode: services.environment.secrets.string(for: .guestExitCode)) == .activate
        ScrollViewReader { proxy in
        Form {
            Section {
                Button {
                    Task { await GuestModeHandler.activateOrAskForCode(services) }
                } label: {
                    Label("Activer le mode invité", systemImage: "person.2.fill")
                        .font(TotemFont.bodyStrong)
                        .foregroundStyle(hasCode ? theme.colors.text : theme.colors.textTertiary)
                        .frame(maxWidth: .infinity)
                }
                .disabled(!hasCode)
                .accessibilityHint(hasCode ? "Affiche l'écran Invité" : "Pose d'abord le code de sortie")
            } header: {
                Text("Mode invité")
            } footer: {
                Text(hasCode
                     ? "Wi-Fi, scènes, musique et infos pratiques, rien de personnel. On en sort par l'engrenage, avec le code."
                     : "Pose d'abord le code de sortie : sans lui, n'importe quel invité pourrait quitter le mode.")
            }

            Section {
                SecureField("Code à 4 chiffres", text: $exitCode)
                    .keyboardType(.numberPad)
                    .focused($focusesCode)
                    .onChange(of: exitCode) { _, value in
                        let digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(GuestRules.exitCodeLength))
                        if digits != value { exitCode = digits }
                    }
                Button("Enregistrer le code") { saveExitCode(exitCode) }
                    .disabled(!GuestRules.isValidExitCode(exitCode))
                if hasCode {
                    Button("Effacer le code", role: .destructive) { saveExitCode("") }
                }
            } header: {
                Text("Code de sortie")
            } footer: {
                Text(codeFeedback ?? (hasCode
                     ? "Code enregistré. Après trois erreurs, l'attente double à chaque essai."
                     : "Aucun code enregistré."))
            }

            GuestWifiFields()
                .id(SettingsTarget.wifi)

            scenesSection

            Section {
                TextEditor(text: $infoText)
                    .frame(minHeight: 120)
                    .onChange(of: infoText) { _, value in
                        services.settings.value.screens.guestInfoText = value
                    }
            } header: {
                Text("Infos pratiques")
            } footer: {
                Text("Digicode, poubelles, numéro utile : rien de secret.")
            }
        }
        .onAppear {
            exitCode = ""
            infoText = services.settings.value.screens.guestInfoText
        }
        .task(id: target) { show(target, hasCode: hasCode, proxy: proxy) }
        }
    }

    private func show(_ target: SettingsTarget?, hasCode: Bool, proxy: ScrollViewProxy) {
        switch target {
        case .exitCode: if !hasCode { focusesCode = true }
        case .wifi: withAnimation { proxy.scrollTo(SettingsTarget.wifi, anchor: .top) }
        case nil: break
        }
    }

    private var scenesSection: some View {
        let chosenIds = services.settings.value.screens.guestSceneIds
        let scenes = services.hue.scenes
        return Section {
            if scenes.isEmpty {
                Text("Aucune scène : relie d'abord le pont Hue.").foregroundStyle(theme.colors.textMuted)
            }
            ForEach(scenes) { scene in
                let isChosen = chosenIds.contains(scene.id)
                Button {
                    toggleScene(scene.id)
                } label: {
                    HStack {
                        Text(scene.roomName.map { "\(scene.name) (\($0))" } ?? scene.name)
                            .foregroundStyle(theme.colors.text)
                        Spacer()
                        if isChosen {
                            Image(systemName: "checkmark").foregroundStyle(theme.colors.accent)
                        }
                    }
                }
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        } header: {
            Text("Scènes des invités")
        } footer: {
            Text("Deux au plus, dans l'ordre du choix ; sans choix, les deux premières du pont.")
        }
    }

    private func saveExitCode(_ code: String) {
        do {
            try services.environment.secrets.set(code, for: .guestExitCode)
            codeFeedback = code.isEmpty ? "Code effacé : le mode Invité ne peut plus s'ouvrir." : "Code de sortie enregistré."
            exitCode = ""
            focusesCode = false
        } catch {
            codeFeedback = error.localizedDescription
        }
    }

    private func toggleScene(_ id: String) {
        var ids = services.settings.value.screens.guestSceneIds
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            ids.append(id)
            if ids.count > GuestRules.sceneCount { ids.removeFirst(ids.count - GuestRules.sceneCount) }
        }
        services.settings.value.screens.guestSceneIds = ids
    }
}
