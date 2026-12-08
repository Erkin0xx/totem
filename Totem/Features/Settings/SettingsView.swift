import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case hueBridge, roomsScenes, music, weather, calendar, bins, kitchen, automations, presence, energy, trips, ambiance, sport
    case work
    case admin
    case sharing
    case homeKit, tv
    case supabase, notifications, iPhoneShortcuts, wakeAlarms, screens, guestMode, guestWifi, waze, style, demo, status, signing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hueBridge: "Pont Hue"
        case .roomsScenes: "Pièces et scènes"
        case .music: "Musique"
        case .weather: "Météo"
        case .calendar: "Agenda"
        case .bins: "Poubelles"
        case .kitchen: "Cuisine"
        case .automations: "Automatisations"
        case .presence: "Présence"
        case .energy: "Énergie"
        case .trips: "Trajets"
        case .ambiance: "Ambiances"
        case .sport: "Sport"
        case .work: "Travail"
        case .admin: "Vie administrative"
        case .sharing: "Partage et dates"
        case .homeKit: "Maison connectée"
        case .tv: "Télé"
        case .supabase: "Supabase"
        case .notifications: "Notifications iPhone"
        case .iPhoneShortcuts: "Raccourcis iPhone"
        case .wakeAlarms: "Réveils"
        case .screens: "Inactivité et Bonne nuit"
        case .guestMode: "Mode invité"
        case .guestWifi: "Wi-Fi invités"
        case .waze: "Destinations Waze"
        case .style: "Style"
        case .demo: "Démo"
        case .status: "État des services"
        case .signing: "Signature"
        }
    }

    var systemImage: String {
        switch self {
        case .hueBridge: "point.3.connected.trianglepath.dotted"
        case .roomsScenes: "lightbulb.2"
        case .music: "music.note"
        case .weather: "cloud.sun"
        case .calendar: "calendar"
        case .bins: "trash"
        case .kitchen: "frying.pan"
        case .automations: "clock.arrow.2.circlepath"
        case .presence: "figure.walk.arrival"
        case .energy: "bolt"
        case .trips: "tram"
        case .ambiance: "flame"
        case .sport: "sportscourt"
        case .work: "briefcase"
        case .admin: "doc.text"
        case .sharing: "heart.text.square"
        case .homeKit: "homekit"
        case .tv: "tv"
        case .supabase: "externaldrive.connected.to.line.below"
        case .notifications: "bell.badge"
        case .iPhoneShortcuts: "square.2.layers.3d"
        case .wakeAlarms: "alarm"
        case .screens: "moon.zzz"
        case .guestMode: "person.2"
        case .guestWifi: "wifi"
        case .waze: "car"
        case .style: "paintpalette"
        case .demo: "theatermasks"
        case .status: "waveform.path.ecg"
        case .signing: "signature"
        }
    }
}

/// Groupes de la barre latérale des Réglages, dans l'ordre d'affichage. Chaque section est dans un seul groupe
/// (testé) : une section ajoutée sans groupe n'apparaîtrait nulle part.
enum SettingsGroup: String, CaseIterable, Identifiable {
    case system, house, daily, screen, iPhone, guests

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Système"
        case .house: "Maison"
        case .daily: "Quotidien"
        case .screen: "Écran"
        case .iPhone: "iPhone"
        case .guests: "Invités"
        }
    }

    /// Système en tête : « État des services » est la section ouverte par défaut, visible sans défiler.
    var sections: [SettingsSection] {
        switch self {
        case .system: [.status, .supabase, .signing, .demo]
        case .house: [.hueBridge, .roomsScenes, .homeKit, .tv, .music, .ambiance, .presence, .automations, .energy, .bins]
        case .daily: [.calendar, .work, .admin, .sharing, .kitchen, .weather, .trips, .waze, .sport]
        case .screen: [.style, .screens]
        case .iPhone: [.notifications, .iPhoneShortcuts, .wakeAlarms]
        case .guests: [.guestMode, .guestWifi]
        }
    }
}

struct SettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selection: SettingsSection? = SettingsView.initialSection

    var body: some View {
        NavigationSplitView {
            ScrollViewReader { proxy in
                List(selection: $selection) {
                    ForEach(SettingsGroup.allCases) { group in
                        Section(group.title) {
                            ForEach(group.sections) { section in
                                Label {
                                    Text(section.title)
                                } icon: {
                                    // La barre latérale peint ses pictos de la teinte, gris foncé ici.
                                    Image(systemName: section.systemImage)
                                        .foregroundStyle(theme.colors.text)
                                }
                                .font(TotemFont.body)
                                    .tag(section)
                                    .id(section)
                            }
                        }
                    }
                }
                // Lignes de 52 pt (plancher de 44, cible de 60) : 30 sections, il en faut le plus possible à l'écran.
                .environment(\.defaultMinListRowHeight, 52)
                // Blanc sur blanc sinon : la ligne choisie prend la teinte, qui est blanche dans le verre noir.
                .tint(theme.colors.surface3)
                .navigationTitle("Réglages")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Fermer") { services.router.dismiss(.settings) }
                            .font(TotemFont.bodyBold)
                    }
                }
                // Section demandée (code du mode Invité, `presentSettings`) ou ouverte au lancement : la barre
                // latérale défile jusqu'à elle, sinon elle peut être sous le bas de l'écran.
                .task { reveal(selection, in: proxy, anchor: .center) }
                .onChange(of: selection) { _, section in reveal(section, in: proxy, anchor: nil) }
            }
        } detail: {
            NavigationStack {
                detail(selection ?? .status)
                    .navigationTitle((selection ?? .status).title)
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .tint(theme.colors.accent)
        .onAppear(perform: showRequestedSection)
        .onChange(of: services.router.requestedSettingsSection) { showRequestedSection() }
    }

    private func reveal(_ section: SettingsSection?, in proxy: ScrollViewProxy, anchor: UnitPoint?) {
        guard let section else { return }
        proxy.scrollTo(section, anchor: anchor)
    }

    private func showRequestedSection() {
        if let section = services.router.takeRequestedSettingsSection() { selection = section }
    }

    @ViewBuilder
    private func detail(_ section: SettingsSection) -> some View {
        switch section {
        case .hueBridge: HueBridgeSettingsView()
        case .roomsScenes: RoomsScenesSettingsView()
        case .music: MusicSettingsView()
        case .weather: WeatherSettingsView()
        case .calendar: CalendarSettingsView()
        case .bins: BinsSettingsView()
        case .kitchen: TimerPresetsEditor()
        case .automations: AutomationsSettingsView()
        case .presence: PresenceSettingsView()
        case .energy: EnergySettingsView()
        case .trips: TripsSettingsView()
        case .ambiance: AmbianceSettingsView()
        case .sport: SportSettingsView()
        case .work: WorkSettingsView()
        case .admin: AdminSettingsView()
        case .sharing: SharingSettingsView()
        case .homeKit: HomeKitSettingsView()
        case .tv: TVSettingsView()
        case .supabase: SupabaseSettingsView()
        case .notifications: PushSettingsView()
        case .iPhoneShortcuts: IPhoneShortcutsSettingsView()
        case .wakeAlarms: WakeAlarmsSettingsView()
        case .screens: ScreensSettingsView()
        case .guestMode: GuestModeSettingsView()
        case .guestWifi: GuestWifiSettingsView()
        case .waze: WazeSettingsView()
        case .style: StyleSettingsView()
        case .demo: DemoSettingsView()
        case .status: ServiceStatusView()
        case .signing: SigningSettingsView()
        }
    }
}

/// Section pas encore écrite par son lot.
struct SettingsPlaceholder: View {
    let lot: String

    var body: some View {
        Form {
            Section {
                Text("Ces réglages arrivent avec le lot \(lot).")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
