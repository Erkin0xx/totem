import SwiftUI

struct StyleSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let style = services.settings.value.style
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(Theme.all) { option in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(option.name)
                                .font(TotemFont.sectionTitle)
                                .foregroundStyle(theme.colors.text)
                                .accessibilityAddTraits(.isHeader)
                            if option.id == theme.id {
                                Text("Actif")
                                    .font(TotemFont.badge)
                                    .foregroundStyle(theme.colors.positive)
                            }
                        }
                        Text(option.summary)
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                        Picker("Verre", selection: Binding(
                            get: { style.glass },
                            set: { choice in
                                services.settings.value.style.themeId = option.id
                                services.settings.value.style.glass = choice
                            }
                        )) {
                            ForEach(GlassChoice.allCases) { choice in
                                Text(choice.label).tag(choice)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(minHeight: theme.space.minTouchFloor)
                        Text(glassDetail(style.glass))
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                        HStack(alignment: .top, spacing: 16) {
                            rendering(option, choice: .frosted, title: "Verre dépoli",
                                      detail: "Flou d'arrière-plan et ombres. Le rendu prévu.")
                            rendering(option, choice: .flat, title: "Aplat translucide",
                                      detail: "Sans flou ni ombre, plus léger si l'iPad rame.")
                        }
                    }
                }
                Text("D'autres styles viendront, chacun avec sa palette et sa mise en page.")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
            .padding(24)
        }
    }

    private func glassDetail(_ choice: GlassChoice) -> String {
        switch choice {
        case .automatic: "Dépoli, sauf si Réduire la transparence, l'économie d'énergie ou une surchauffe demandent l'aplat."
        case .frosted: "Toujours dépoli."
        case .flat: "Toujours en aplat."
        }
    }

    /// Le rendu en vigueur est entouré ; un toucher fixe ce rendu.
    private func rendering(_ option: Theme, choice: GlassChoice, title: String, detail: String) -> some View {
        let flat = choice == .flat
        let isSelected = option.id == theme.id && theme.materials.usesBlur == !flat
        return Button {
            services.settings.value.style.themeId = option.id
            services.settings.value.style.glass = choice
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                StylePreview()
                    .environment(\.theme, option.flattened(flat))
                    .environment(\.isInsideGlass, false)
                    .frame(height: 190)
                    .clipShape(.rect(cornerRadius: theme.shape.controlRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
                            .strokeBorder(isSelected ? theme.colors.primary : theme.colors.border,
                                          lineWidth: isSelected ? 3 : 1)
                    }
                HStack(spacing: 8) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? theme.colors.primary : theme.colors.textMuted)
                    Text(title)
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                }
                Text(detail)
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Aperçu figé d'un style : fond, une carte, une lampe allumée et le bouton principal.
private struct StylePreview: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            ThemeBackdrop(fullScreen: false)
            HStack(spacing: 12) {
                Card(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("18:38")
                            .font(.system(size: 34, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.colors.text)
                        HStack(spacing: 8) {
                            IconCircle(systemImage: "lightbulb.fill", fill: Color(hex: 0xFFC46B),
                                       foreground: theme.colors.inkDark, diameter: 32, glows: true)
                            Text("Salon")
                                .font(TotemFont.captionBold)
                                .foregroundStyle(theme.colors.text)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .glass(RoundedRectangle(cornerRadius: 14, style: .continuous), role: .control)
                    }
                }
                VStack(spacing: 10) {
                    Text("Scène")
                        .font(TotemFont.captionBold)
                        .foregroundStyle(theme.colors.text)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .glass(RoundedRectangle(cornerRadius: 14, style: .continuous), role: .control)
                    Text("Tout éteindre")
                        .font(TotemFont.captionBold)
                        .foregroundStyle(theme.colors.primaryText)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(theme.colors.primary, in: .rect(cornerRadius: 14, style: .continuous))
                }
                .frame(width: 110)
            }
            .padding(16)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
