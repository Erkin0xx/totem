import SwiftUI

/// Réglages, Wi-Fi invités : le réseau montré dans la fenêtre du QR (mode Erki) et sur l'écran Invité.
struct GuestWifiSettingsView: View {
    var body: some View {
        Form {
            GuestWifiFields()
        }
    }
}

/// SSID et mot de passe (trousseau) du Wi-Fi invités, avec l'aperçu du QR. Partagé par les sections
/// Wi-Fi invités et Mode invité des Réglages : les deux écrivent au même endroit.
struct GuestWifiFields: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var ssid = ""
    @State private var password = ""
    @State private var feedback: String?
    @State private var showsQR = false
    @State private var isLoaded = false

    var body: some View {
        Section {
            TextField("Nom du réseau (SSID)", text: $ssid)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
                .onAppear(perform: load)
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
            Button("Afficher le QR code") { showsQR = true }
                .disabled(GuestWifi.current(services).payload == nil)
                .frame(minHeight: 44)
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
                .onHomeReturnOrCover { showsQR = false }
                .onAppear {
                    if DebugLaunch.opensSettingsWifiQR, GuestWifi.current(services).payload != nil { showsQR = true }
                }
        } header: {
            Text("Wi-Fi invités")
        } footer: {
            Text(feedback ?? "Réseau WPA. Le mot de passe reste dans le trousseau de l'iPad ; sans mot de passe, le QR annonce un réseau ouvert.")
        }
    }

    /// Une seule fois : une ligne qui réapparaît au défilement ne doit pas écraser une saisie en cours.
    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        ssid = services.settings.value.screens.guestWifiSSID
        password = services.environment.secrets.string(for: .guestWifiPassword) ?? ""
    }

    private func savePassword() {
        do {
            try services.environment.secrets.set(password, for: .guestWifiPassword)
            feedback = password.isEmpty ? "Mot de passe effacé." : "Mot de passe enregistré dans le trousseau."
        } catch {
            feedback = error.localizedDescription
        }
    }
}
