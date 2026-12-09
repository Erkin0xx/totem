import SwiftUI

/// Écran et style : verre, luminosité, retour à l'accueil, écran noir de la maison vide.
struct DisplaySettingsView: View {
    @Environment(AppServices.self) private var services

    private static let homeReturnChoices = [0, 1, 2, 5, 10, 15, 30, 60]

    var body: some View {
        @Bindable var settings = services.settings
        let automations = $settings.value.automations
        Form {
            Section {
                Picker("Verre", selection: $settings.value.style.glass) {
                    ForEach(GlassChoice.allCases) { Text($0.label).tag($0) }
                }
            } header: {
                Text("Style")
            } footer: {
                Text(glassFooter(settings.value.style.glass))
            }

            Section {
                Toggle("Suivre le soleil", isOn: automations.screenBrightnessEnabled)
                    .onChange(of: settings.value.automations.screenBrightnessEnabled) { services.automations?.wake() }
                if settings.value.automations.screenBrightnessEnabled {
                    SettingsPercentSlider(title: "Le jour", value: automations.dayBrightness)
                    SettingsPercentSlider(title: "La nuit", value: automations.nightBrightness)
                    Stepper(value: automations.brightnessTransitionMinutes, in: 0...180, step: 15) {
                        LabeledContent("Fondu", value: "\(settings.value.automations.brightnessTransitionMinutes) min")
                    }
                }
            } header: {
                Text("Luminosité")
            } footer: {
                Text(settings.value.automations.screenBrightnessEnabled
                     ? "Le fondu est centré sur le lever et sur le coucher du soleil."
                     : "Coupé : Totem remet l'écran à la luminosité du jour, puis n'y touche plus.")
            }

            Section {
                Picker("Après", selection: $settings.value.screens.homeReturnAfterMinutes) {
                    ForEach(Self.homeReturnChoices, id: \.self) { minutes in
                        Text(minutes == 0 ? "Jamais" : "\(minutes) min").tag(minutes)
                    }
                }
            } header: {
                Text("Retour à l'accueil")
            } footer: {
                Text("Sans toucher l'écran, Totem ferme tout et revient à l'accueil, sauf en cuisine, devant la cheminée et en Bonne nuit ou Invité.")
            }

            Section {
                Picker("Se cache après", selection: $settings.value.screens.dockHideAfterSeconds) {
                    ForEach(DockRules.hideChoices, id: \.self) { seconds in
                        Text(DockRules.hideChoiceLabel(seconds)).tag(seconds)
                    }
                }
            } header: {
                Text("Dock")
            } footer: {
                Text("Le dock du bas se montre d'un toucher sur la poignée et se cache seul après ce délai sans toucher.")
            }

            Section {
                Toggle("Écran noir quand la maison est vide", isOn: automations.absenceBlackoutEnabled)
                if settings.value.automations.absenceBlackoutEnabled {
                    Stepper(value: automations.blackoutRelockMinutes, in: 1...30) {
                        LabeledContent("Noir de nouveau après", value: "\(settings.value.automations.blackoutRelockMinutes) min")
                    }
                }
            } header: {
                Text("Inactivité")
            } footer: {
                Text("Un toucher rallume l'écran un instant.")
            }
        }
    }

    private func glassFooter(_ choice: GlassChoice) -> String {
        switch choice {
        case .automatic: "Dépoli, sauf si Réduire la transparence, l'économie d'énergie ou la chaleur demandent l'aplat."
        case .frosted: "Flou et ombres, toujours."
        case .flat: "Sans flou ni ombre, plus léger pour l'iPad."
        }
    }
}

/// Pourcentage réglé au curseur, valeur affichée à droite du titre.
struct SettingsPercentSlider: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: FrenchFormat.paris.percent(value * 100))
            TotemSlider(value: $value, range: 0.05...1, accessibilityLabel: title)
        }
    }
}

/// Lumières : le pont, ce que montre l'accueil, les ambiances et les accessoires de l'app Maison.
struct LightsSettingsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        let hue = services.hue
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: settings.value.hue.homeRoomIds)
        let chosen = settings.value.hue.homeModeSceneIds
        Form {
            Section {
                SettingsLink(subpage: .hueBridge, value: bridgeText(hue))
                SettingsLink(subpage: .roomsScenes)
                SettingsLink(subpage: .ambiance)
            }
            Section {
                ForEach(0..<HomeModeRules.modeCount, id: \.self) { place in
                    Picker(place == 0 ? "Premier mode" : "Second mode", selection: modeBinding(place)) {
                        let automatic = HomeModeRules.automatic(place: place, scenes: hue.scenes, chosen: chosen,
                                                                homeRooms: rooms)
                        Text(automatic.map { "Automatique (\($0.name))" } ?? "Automatique")
                            .tag(String?.none)
                        ForEach(hue.scenes) { scene in
                            Text(scene.roomName.map { "\(scene.name), \($0)" } ?? scene.name)
                                .tag(String?.some(scene.id))
                        }
                    }
                    .disabled(hue.scenes.isEmpty)
                }
            } header: {
                Text("Modes de l'Accueil")
            } footer: {
                Text("Les deux boutons sous les pièces de la carte des lampes. Automatique : une scène nommée « Chaleureux », puis « Jour » ou « Lumineux », sinon les premières scènes. Les autres scènes restent à un appui long sur la carte.")
            }
            Section {
                SettingsLink(subpage: .homeKit)
            } footer: {
                Text("En lecture seule : Totem ne commande que les lampes Hue.")
            }
        }
    }

    private func modeBinding(_ place: Int) -> Binding<String?> {
        let settings = services.settings
        let hue = services.hue
        return Binding {
            HomeModeRules.choice(place: place, chosen: settings.value.hue.homeModeSceneIds, scenes: hue.scenes)
        } set: { id in
            var ids = settings.value.hue.homeModeSceneIds
            while ids.count < HomeModeRules.modeCount { ids.append(nil) }
            ids[place] = id
            // La même scène ne peut pas tenir les deux boutons : l'autre place repasse en automatique.
            if let id { for other in ids.indices where other != place && ids[other] == id { ids[other] = nil } }
            settings.value.hue.homeModeSceneIds = ids
        }
    }

    private func bridgeText(_ hue: any HueService) -> String {
        if hue.mode == .demo { return "Démo" }
        return switch hue.connection {
        case .connected: "Relié"
        case .connecting: "Connexion"
        case .notConfigured: "Non relié"
        case .unreachable: "Injoignable"
        }
    }
}

/// Vie pratique : poubelles, minuteurs, vie administrative, partage et dates.
struct DailySettingsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        Form {
            Section {
                SettingsLink(subpage: .bins)
                SettingsLink(subpage: .kitchen, value: "\(services.settings.value.kitchen.timerPresets.count)")
            }
            Section {
                SettingsLink(subpage: .admin)
                SettingsLink(subpage: .sharing)
            }
        }
    }
}

/// iPhone : notifications, raccourcis et réveils de demain.
struct IPhoneSettingsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let settings = services.settings.value
        let links = ShortcutCatalog.all.filter { settings.shortcuts.link(for: $0.id) != nil }.count
        Form {
            Section {
                SettingsLink(subpage: .notifications, value: settings.notifications.channel.label)
                SettingsLink(subpage: .iPhoneShortcuts, value: "\(links) sur \(ShortcutCatalog.all.count)")
                SettingsLink(subpage: .wakeAlarms, value: settings.wakeAlarms.alarms.isEmpty ? "Aucun" : "\(settings.wakeAlarms.alarms.count)")
            } footer: {
                Text("Ce que Totem envoie à l'iPhone, et ce que l'iPhone lui envoie.")
            }
        }
    }
}

/// Avancé : démo, essais, journaux, Supabase, signature et clés de notification. Rien qu'on règle souvent.
struct AdvancedSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var showsServices = false
    @State private var isSwitching = false

    var body: some View {
        Form {
            Section {
                Toggle("Données de démonstration", isOn: demoEverywhere)
                    .disabled(isSwitching)
                DisclosureGroup("Par service", isExpanded: $showsServices) {
                    ForEach(ServiceDomain.allCases) { domain in
                        let choice = choice(for: domain)
                        Toggle(domain.label, isOn: demo(domain))
                            .disabled(isSwitching || !choice.isLiveAvailable)
                            .accessibilityValue(choice.effective == .demo ? "Démo" : "Réel")
                    }
                }
            } header: {
                Text("Démo")
            } footer: {
                Text("Données factices, signalées par un badge « Démo ».")
            }

            DemoTrialsSection()

            Section("Journaux") {
                SettingsLink(subpage: .journal)
                SettingsLink(subpage: .sentMessages)
            }

            Section {
                SettingsLink(subpage: .supabase, value: services.supabase.auth.mode == .demo ? "Démo" : services.supabase.auth.health.summary)
                SettingsLink(subpage: .signing)
            }

            PushKeysRegenerationSection()
        }
    }

    private func choice(for domain: ServiceDomain) -> DomainModeChoice {
        DomainModeChoice(requested: services.requestedMode(for: domain), isLiveAvailable: AppServices.isLiveAvailable(domain))
    }

    private var demoEverywhere: Binding<Bool> {
        Binding {
            SettingsStatusRules.isDemoEverywhere(ServiceDomain.allCases.map(choice(for:)))
        } set: { demo in
            // Une bascule à la fois : la suivante attend que tous les services aient changé de mode.
            guard !isSwitching else { return }
            isSwitching = true
            Task {
                for domain in ServiceDomain.allCases {
                    let mode = SettingsStatusRules.modeForAll(demo: demo, isLiveAvailable: AppServices.isLiveAvailable(domain))
                    await services.setMode(mode, for: domain)
                }
                isSwitching = false
            }
        }
    }

    /// Un service sans version réelle montre la démo qui tourne, pas le mode demandé.
    private func demo(_ domain: ServiceDomain) -> Binding<Bool> {
        Binding {
            choice(for: domain).effective == .demo
        } set: { demo in
            guard !isSwitching else { return }
            isSwitching = true
            Task {
                await services.setMode(demo ? .demo : .live, for: domain)
                isSwitching = false
            }
        }
    }
}

/// Essais en démo : simuler une arrivée ou un départ, vérifier les lampes oubliées sans attendre.
private struct DemoTrialsSection: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        if let presence = services.supabase.presence as? any PresenceSimulating {
            Section {
                Button("Simuler une arrivée") { Task { await presence.simulate(.arrive) } }
                Button("Simuler un départ") { Task { await presence.simulate(.leave) } }
                if let engine = services.automationEngine {
                    Button("Vérifier les lampes oubliées") { Task { await engine.checkForgottenLightsNow() } }
                        .disabled(services.supabase.presence.state != .absent)
                    Button("Évaluer les automatisations") { engine.wake() }
                }
            } header: {
                Text("Essais")
            } footer: {
                Text("Les réactions s'inscrivent dans le journal des automatisations.")
            }
        }
    }
}
