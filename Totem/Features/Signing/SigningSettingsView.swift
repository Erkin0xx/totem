import SwiftUI

/// Provisoire (socle) : date d'expiration lue dans `embedded.mobileprovision`.
struct SigningSettingsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        Form {
            Section {
                LabeledContent("Expiration du profil") {
                    if let date = services.signing.expirationDate {
                        Text(FrenchFormat(time: services.environment.time).longDate(date))
                    } else {
                        Text("Inconnue")
                    }
                }
            } footer: {
                Text("La lecture réelle du profil arrive avec le lot Signature et CI.")
            }
        }
    }
}
