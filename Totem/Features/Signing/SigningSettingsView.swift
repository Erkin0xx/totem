import SwiftUI

/// Expiration du profil de signature, marche à suivre pour le renouveler, version de l'app.
struct SigningSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    private let appVersion = AppVersion(infoDictionary: Bundle.main.infoDictionary)
    private let bundleIdentifier = Bundle.main.bundleIdentifier ?? "?"

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: services.environment.clock.now)
        }
        .onAppear { services.signing.refresh() }
    }

    private func content(now: Date) -> some View {
        let signing = services.signing
        let format = FrenchFormat(time: services.environment.time)
        return Form {
            Section {
                if let profile = signing.profile {
                    let warn = SigningRules.shouldWarn(expiration: profile.expirationDate, now: now)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(SigningRules.expirationText(profile.expirationDate, now: now, format: format))
                            .font(TotemFont.sectionTitle)
                            .foregroundStyle(warn ? theme.colors.danger : theme.colors.text)
                        Text(remainingCaption(profile.expirationDate, now: now))
                            .font(TotemFont.body)
                            .foregroundStyle(warn ? theme.colors.danger : theme.colors.textMuted)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                    row("Nom du profil", profile.name)
                    row("Équipe", profile.teamName)
                    row("Identifiant d'application", profile.applicationIdentifier)
                    if let created = profile.creationDate {
                        row("Créé le", "\(format.longDate(created)) à \(format.clock(created))")
                    }
                    row("Appareils inscrits", "\(profile.provisionedDeviceCount)")
                } else {
                    Text("Date d'expiration inconnue")
                        .font(TotemFont.bodyBold)
                        .frame(minHeight: theme.space.minTouch)
                }
                if let message = signing.health.message {
                    Text(message).foregroundStyle(theme.colors.textMuted)
                }
                Button("Relire le profil") { services.signing.refresh() }
                    .frame(maxWidth: .infinity, minHeight: theme.space.minTouch, alignment: .leading)
            } header: {
                HStack(spacing: 8) {
                    Text("Profil de signature")
                    DemoBadgeIfNeeded(mode: signing.mode)
                }
            } footer: {
                Text("Avec un compte Apple gratuit, le profil dure 7 jours. Un bandeau prévient deux jours avant.")
            }

            Section {
                step("Installée par SideStore, recommandé pour la borne",
                     "Ouvrir SideStore sur l'iPad, onglet « My Apps », toucher « Refresh All » (ou le compteur de jours de Totem). Le VPN local de SideStore doit être actif.")
                step("Installée par Xcode",
                     "Brancher l'iPad au Mac, ouvrir le projet dans Xcode et relancer Totem sur l'iPad.")
                step("Ensuite",
                     "Toucher « Relire le profil » : la nouvelle date doit apparaître.")
            } header: {
                Text("Renouveler")
            } footer: {
                Text("SideStore ajoute l'identifiant de l'équipe à celui de l'app : les copies installées par SideStore et par Xcode sont deux apps distinctes, avec leurs propres réglages et leur propre trousseau, et chacune prend une des 3 places du compte gratuit. Chaque copie ne se renouvelle que par l'outil qui l'a installée. Les nouvelles versions arrivent dans SideStore par la source Totem.")
            }

            Section("Application") {
                row("Version", appVersion.version)
                row("Build", appVersion.build)
                row("Identifiant", bundleIdentifier)
            }
        }
    }

    private func remainingCaption(_ expiration: Date, now: Date) -> String {
        let remaining = SigningRules.remainingText(expiration: expiration, now: now)
        return SigningRules.isExpired(expiration, now: now) ? remaining : "Reste \(remaining)"
    }

    private func row(_ label: String, _ value: String?) -> some View {
        LabeledContent(label, value: value ?? "Inconnu")
            .font(TotemFont.body)
            .frame(minHeight: 44)
    }

    private func step(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.text)
            Text(text)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
