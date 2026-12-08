import SwiftUI

/// Accessoires de l'app Maison, par pièce, en lecture seule.
struct HomeKitSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let service = services.homeKit
        Form {
            Section {
                LabeledContent("Source", value: service.mode == .demo ? "Démo" : (service.snapshot?.homeName ?? "App Maison"))
                if let message = service.health.message {
                    Text(message)
                        .foregroundStyle(theme.colors.warning)
                }
            } header: {
                Text("Source")
            } footer: {
                Text(footer)
            }

            let rooms = HomeKitRules.rooms(service.snapshot?.accessories ?? [])
            if rooms.isEmpty, service.status == .loaded {
                Section("Accessoires") {
                    Text("Aucun accessoire.")
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            ForEach(rooms) { room in
                Section(room.name) {
                    ForEach(room.accessories) { accessory in
                        HomeAccessoryRow(accessory: accessory)
                    }
                }
            }
        }
        .task { await services.homeKit.refresh() }
    }

    private var footer: String {
        HomeKitServiceFactory.isLiveAvailable
            ? "Lecture seule : Totem ne commande jamais ces accessoires."
            : "Démo seulement : HomeKit n'est pas signable avec un compte Apple gratuit."
    }
}

private struct HomeAccessoryRow: View {
    @Environment(\.theme) private var theme
    let accessory: HomeAccessory

    var body: some View {
        let attention = HomeKitRules.needsAttention(accessory)
        HStack(spacing: 14) {
            Image(systemName: accessory.kind.systemImage)
                .font(.system(size: 20))
                .foregroundStyle(accessory.isReachable ? theme.colors.accent : theme.colors.textMuted)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(accessory.name)
                .foregroundStyle(accessory.isReachable ? theme.colors.text : theme.colors.textMuted)
            Spacer(minLength: 12)
            Text(HomeKitRules.summary(accessory))
                .font(.callout.monospacedDigit())
                .foregroundStyle(attention ? theme.colors.warning : theme.colors.textMuted)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
