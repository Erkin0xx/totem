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

struct SettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selection: SettingsSection? = SettingsView.initialSection

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.systemImage)
                    .font(TotemFont.body)
                    .frame(minHeight: theme.space.minTouch)
                    .tag(section)
            }
            .navigationTitle("Réglages")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fermer") { services.router.dismiss(.settings) }
                        .font(TotemFont.bodyBold)
                }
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
