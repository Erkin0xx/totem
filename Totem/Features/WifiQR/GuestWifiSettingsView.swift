import SwiftUI

/// Wi-Fi invités (SSID, mot de passe au trousseau), mode Invité (scènes, infos pratiques, code de sortie).
struct GuestWifiSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var ssid = ""
    @State private var password = ""
    @State private var exitCode = ""
    @State private var infoText = ""
    @State private var feedback: String?
    @State private var showsQR = false

    var body: some View {
        let screens = services.settings.value.screens
        let scenes = services.hue.scenes
        Form {
            Section {
                TextField("Nom du réseau (SSID)", text: $ssid)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                    .onChange(of: ssid) { _, value in
                        services.settings.value.screens.guestWifiSSID = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                SecureField("Mot de passe", text: $password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                Button("Enregistrer le mot de passe") { savePassword() }
                    .disabled(password == (services.environment.secrets.string(for: .guestWifiPassword) ?? ""))
                    .frame(minHeight: 44)
                // Présenté ici et non par le routeur : `.wifiQR` remplacerait les Réglages, et fermer
                // le QR ramènerait à l'accueil au lieu de revenir ici.
                Button("Afficher le QR code") { showsQR = true }
                .disabled(GuestWifi.current(services).payload == nil)
                .frame(minHeight: 44)
            } header: {
                Text("Wi-Fi invités")
            } footer: {
                Text("Réseau WPA. Le mot de passe reste dans le trousseau de l'iPad ; sans mot de passe, le QR annonce un réseau ouvert.")
            }

            Section {
                SecureField("Code à 4 chiffres", text: $exitCode)
                    .keyboardType(.numberPad)
                    .frame(minHeight: 44)
                    .onChange(of: exitCode) { _, value in
                        let digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(GuestRules.exitCodeLength))
                        if digits != value { exitCode = digits }
                    }
                Button("Enregistrer le code") { saveExitCode(exitCode) }
                    .disabled(!GuestRules.isValidExitCode(exitCode))
                    .frame(minHeight: 44)
                if services.environment.secrets.string(for: .guestExitCode) != nil {
                    Button("Effacer le code", role: .destructive) { saveExitCode("") }
                        .frame(minHeight: 44)
                }
            } header: {
                Text("Sortie du mode Invité")
            } footer: {
                Text(services.environment.secrets.string(for: .guestExitCode) == nil
                     ? "Aucun code : le mode Invité ne peut pas s'ouvrir. Après trois erreurs, l'attente double à chaque essai."
                     : "Code enregistré dans le trousseau. Après trois erreurs, l'attente double à chaque essai (30 s, 1 min, 2 min...).")
            }

            Section {
                if scenes.isEmpty {
                    Text("Aucune scène : relie d'abord le pont Hue.").foregroundStyle(theme.colors.textMuted)
                }
                ForEach(scenes) { scene in
                    let isChosen = screens.guestSceneIds.contains(scene.id)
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
                        .frame(minHeight: 44)
                    }
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            } header: {
                Text("Scènes proposées aux invités")
            } footer: {
                Text("Deux au plus, dans l'ordre du choix. Sans choix, les deux premières scènes du pont.")
            }

            Section {
                TextEditor(text: $infoText)
                    .frame(minHeight: 120)
                    .onChange(of: infoText) { _, value in
                        services.settings.value.screens.guestInfoText = value
                    }
            } header: {
                Text("Infos pratiques")
            } footer: {
                Text("Affichées sur l'écran Invité : digicode, poubelles, numéro utile. Rien de secret.")
            }

            if let feedback {
                Section { Text(feedback).foregroundStyle(theme.colors.textMuted) }
            }
        }
        .onAppear(perform: load)
        .fullScreenCover(isPresented: $showsQR) {
            ZStack {
                theme.colors.background.ignoresSafeArea()
                WifiQRView { showsQR = false }
            }
            .environment(services)
            .environment(\.theme, theme)
            .preferredColorScheme(theme.colorScheme)
            .statusBarHidden()
        }
    }

    private func load() {
        let screens = services.settings.value.screens
        ssid = screens.guestWifiSSID
        password = services.environment.secrets.string(for: .guestWifiPassword) ?? ""
        exitCode = ""
        infoText = screens.guestInfoText
    }

    private func savePassword() {
        do {
            try services.environment.secrets.set(password, for: .guestWifiPassword)
            feedback = password.isEmpty ? "Mot de passe effacé." : "Mot de passe enregistré dans le trousseau."
        } catch {
            feedback = error.localizedDescription
        }
    }

    private func saveExitCode(_ code: String) {
        do {
            try services.environment.secrets.set(code, for: .guestExitCode)
            feedback = code.isEmpty ? "Code effacé : le mode Invité ne peut plus s'ouvrir." : "Code de sortie enregistré."
            exitCode = ""
        } catch {
            feedback = error.localizedDescription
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
