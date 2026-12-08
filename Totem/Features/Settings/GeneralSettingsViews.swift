import SwiftUI

struct StyleSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                ForEach(Theme.all) { option in
                    let isSelected = option.id == theme.id
                    Button {
                        services.settings.value.style.themeId = option.id
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                ForEach([option.colors.background, option.colors.surface, option.colors.surface2,
                                         option.colors.accent, option.colors.positive], id: \.self) { color in
                                    Circle().fill(color).frame(width: 22, height: 22)
                                        .overlay(Circle().strokeBorder(theme.colors.border, lineWidth: 1))
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(theme.colors.primary)
                                }
                            }
                            Text(option.name)
                                .font(TotemFont.tileName)
                                .foregroundStyle(theme.colors.text)
                            Text(option.summary)
                                .font(TotemFont.status)
                                .foregroundStyle(theme.colors.textMuted)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.cardRadius))
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: theme.shape.cardRadius)
                                    .strokeBorder(theme.colors.primary, lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(24)
        }
    }
}

struct DemoSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var modeError: String?

    var body: some View {
        Form {
            Section {
                ForEach(ServiceDomain.allCases) { domain in
                    Picker(domain.label, selection: Binding(
                        get: { services.requestedMode(for: domain) },
                        set: { mode in Task { await services.setMode(mode, for: domain) } }
                    )) {
                        ForEach(ServiceMode.allCases, id: \.self) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                }
            } footer: {
                Text("En Démo, le service montre des données factices, signalées par un badge. Le simulateur démarre tout en Démo.")
            }
            if let presence = services.supabase.presence as? any PresenceSimulating {
                Section("Simuler la présence") {
                    Button("Simuler une arrivée") { Task { await presence.simulate(.arrive) } }
                    Button("Simuler un départ") { Task { await presence.simulate(.leave) } }
                }
            }
            Section {
                ForEach(HouseMode.allCases) { mode in
                    Button("Activer le mode \(mode.label)") {
                        Task {
                            do {
                                modeError = nil
                                try await services.house.activateMode(mode)
                                services.router.dismiss(.settings)
                            } catch {
                                modeError = error.localizedDescription
                            }
                        }
                    }
                }
            } header: {
                Text("Modes")
            } footer: {
                if let modeError {
                    Text(modeError).foregroundStyle(theme.colors.danger)
                }
            }
        }
    }
}

struct ServiceStatusView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        Form {
            Section {
                ForEach(ServiceDomain.allCases) { domain in
                    let status = self.status(for: domain)
                    HStack(spacing: 12) {
                        Circle()
                            .fill(status.mode == .demo ? Color.orange : (status.health == .ok ? Color.green : Color.red))
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(domain.label)
                            if let detail = status.detail {
                                Text(detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(status.mode == .demo ? "Démo" : status.health.summary)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("Point orange : Démo. Vert : réel et fonctionnel. Rouge : réel avec un problème.")
            }
        }
    }

    private func status(for domain: ServiceDomain) -> (mode: ServiceMode, health: ServiceHealth, detail: String?) {
        let service: any TotemService = switch domain {
        case .hue: services.hue
        case .music: services.music
        case .airplay: services.airplay
        case .weather: services.weather
        case .calendar: services.calendar
        case .contacts: services.contacts
        case .holidays: services.holidays
        case .supabase: services.supabase.auth
        case .energy: services.energy
        case .notifications: services.notifier
        case .device: services.device
        case .signing: services.signing
        case .trips: services.transit
        case .sport: services.sport
        case .sites: services.sites
        case .schoolHolidays: services.schoolHolidays
        case .outings: services.outings
        case .health: services.health
        case .homeKit: services.homeKit
        }
        var health = service.health
        var detail = service.health.message
        if domain == .trips {
            // Deux services : Tisséo et les temps de trajet. Le moins bon des deux donne la couleur.
            let travel = services.travelTimes.health
            if health == .ok { health = travel }
            detail = [service.health.message, travel.message.map { "Temps de trajet : \($0)" }]
                .compactMap { $0 }.joined(separator: " ").nonEmptyTrimmed
        }
        if !AppServices.isLiveAvailable(domain) {
            detail = switch domain {
            case .health: "HealthKit n'est pas signable par SideStore avec le compte gratuit (décision 016)."
            case .homeKit: "HomeKit n'est pas signable par SideStore avec le compte gratuit (décision 018)."
            default: "Version réelle pas encore livrée."
            }
        }
        return (service.mode, health, detail)
    }
}
