import SwiftUI

extension AppServices {
    /// Mode et santé d'un domaine. Trajets réunit Tisséo et les temps de trajet : le moins bon des deux compte.
    func serviceStatus(for domain: ServiceDomain) -> ServiceStatus {
        let service = totemService(for: domain)
        var health = service.health
        if domain == .trips, health == .ok { health = travelTimes.health }
        return ServiceStatus(mode: service.mode, health: health)
    }

    /// Résumé de la ligne État : services réels en panne et signature qui expire bientôt.
    var statusSummary: SettingsStatusSummary {
        let expiration = signing.profile?.expirationDate
        return SettingsStatusRules.summary(ServiceDomain.allCases.map(serviceStatus(for:)),
                                           signingWarns: SigningRules.shouldWarn(expiration: expiration,
                                                                                 now: environment.clock.now))
    }

    fileprivate func totemService(for domain: ServiceDomain) -> any TotemService {
        switch domain {
        case .hue: hue
        case .music: music
        case .airplay: airplay
        case .weather: weather
        case .calendar: calendar
        case .contacts: contacts
        case .holidays: holidays
        case .supabase: supabase.auth
        case .energy: energy
        case .notifications: notifier
        case .device: device
        case .signing: signing
        case .trips: transit
        case .sport: sport
        case .sites: sites
        case .schoolHolidays: schoolHolidays
        case .outings: outings
        case .health: health
        case .homeKit: homeKit
        }
    }
}

/// Page État : ce qui demande une action d'abord (signature qui expire comprise), puis la signature, puis
/// chaque service.
struct ServiceStatusView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let domains = ServiceDomain.allCases
        let issues = domains.filter { services.serviceStatus(for: $0).hasIssue }
        TimelineView(.everyMinute) { _ in
            let now = services.environment.clock.now
            let expiration = services.signing.profile?.expirationDate
            let signingWarns = SigningRules.shouldWarn(expiration: expiration, now: now)
            Form {
                if !issues.isEmpty || signingWarns {
                    Section("À vérifier") {
                        if signingWarns { signingLink(expiration: expiration, now: now, warns: true) }
                        ForEach(issues) { row($0) }
                    }
                }
                if !signingWarns {
                    Section("Signature") {
                        signingLink(expiration: expiration, now: now, warns: false)
                    }
                }
                Section {
                    ForEach(domains.filter { !issues.contains($0) }) { row($0) }
                } header: {
                    Text("Services")
                } footer: {
                    Text("Pour passer un service en démo ou en réel : Avancé.")
                }
            }
        }
    }

    private func signingLink(expiration: Date?, now: Date, warns: Bool) -> some View {
        SettingsLink(subpage: .signing, value: expiration.map {
            SigningRules.expirationText($0, now: now, format: FrenchFormat(time: services.environment.time))
        } ?? "Expiration inconnue")
        .foregroundStyle(warns ? theme.colors.warning : theme.colors.text)
    }

    private func row(_ domain: ServiceDomain) -> some View {
        let status = services.serviceStatus(for: domain)
        let detail = detail(domain, status: status)
        return HStack(spacing: theme.space.grid) {
            Circle()
                .fill(color(status))
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(domain.label)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer(minLength: theme.space.grid)
            Text(status.mode == .demo ? "Démo" : status.health.summary)
                .foregroundStyle(theme.colors.textMuted)
        }
        .accessibilityElement(children: .combine)
    }

    /// Vert : réel et fonctionnel. Orange : réel avec un problème. Gris : démo.
    private func color(_ status: ServiceStatus) -> Color {
        if status.mode == .demo { return theme.colors.textTertiary }
        return status.hasIssue ? theme.colors.warning : theme.colors.positive
    }

    private func detail(_ domain: ServiceDomain, status: ServiceStatus) -> String? {
        if !AppServices.isLiveAvailable(domain) {
            return switch domain {
            case .health, .homeKit: "Pas signable avec un compte Apple gratuit."
            default: "Version réelle pas encore livrée."
            }
        }
        guard status.mode == .live else { return nil }
        return status.health.message
    }
}
