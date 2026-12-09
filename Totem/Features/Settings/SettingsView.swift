import SwiftUI
import UIKit

/// Réglages façon iPadOS (décision 027) : une barre latérale de quatorze entrées à icône de couleur, une page par
/// entrée, et des sous-pages pour ce qui est rare ou long. Le bouton « OK » de la barre latérale ferme tout,
/// quelle que soit la page ouverte à droite.
struct SettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selection: SettingsSection? = SettingsView.initialRoute.section
    @State private var path: [SettingsSubpage] = SettingsView.initialRoute.subpage.map { [$0] } ?? []
    @State private var target: SettingsTarget? = SettingsView.initialRoute.target

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            let section = selection ?? .status
            NavigationStack(path: $path) {
                SettingsPage(section: section, target: target)
                    .navigationTitle(section.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(for: SettingsSubpage.self) { subpage in
                        SettingsSubpageView(subpage: subpage)
                            .navigationTitle(subpage.title)
                            .navigationBarTitleDisplayMode(.inline)
                    }
            }
            // Une autre entrée repart de sa page, sans la pile de la précédente.
            .id(section)
        }
        .navigationSplitViewStyle(.balanced)
        .tint(theme.colors.accent)
        // Lignes de 60 pt partout (cible du CDC) ; rien de vitré dans une liste qui défile.
        .environment(\.defaultMinListRowHeight, theme.space.minTouch)
        .environment(\.flattensGlass, true)
        .toggleStyle(SettingsToggleStyle())
        .onAppear(perform: showRequestedRoute)
        .onChange(of: services.router.requestedSettingsRoute) { showRequestedRoute() }
        .accessibilityAction(.escape) { close() }
    }

    private var sidebar: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(
                get: { selection },
                set: { section in
                    selection = section
                    path = []
                    target = nil
                }
            )) {
                ForEach(SettingsGroup.allCases) { group in
                    Section {
                        ForEach(group.sections) { section in
                            SettingsSidebarRow(section: section)
                                .tag(section)
                                .id(section)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            // Quatorze entrées visibles sans défiler : 44 pt, le plancher admis pour les lignes de liste.
            .environment(\.defaultMinListRowHeight, theme.space.minTouchFloor)
            // Ligne choisie en gris clair : la teinte du thème est blanche, le texte y disparaîtrait.
            .tint(theme.colors.surface3)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            // Entrée ouverte au lancement ou demandée (code du mode Invité) : en haut de la liste, pour que le clavier
            // qui s'ouvre sur sa page ne la recouvre pas.
            .task { if let selection { proxy.scrollTo(selection, anchor: .top) } }
            // Le clavier réduit la liste après coup : l'entrée ouverte remonte au-dessus de lui.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                if let selection { withAnimation { proxy.scrollTo(selection, anchor: .top) } }
            }
            .onChange(of: selection) { _, section in
                if let section { proxy.scrollTo(section) }
            }
        }
    }

    private var header: some View {
        HStack(spacing: theme.space.grid) {
            Text("Réglages")
                .font(TotemFont.title)
                .foregroundStyle(theme.colors.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(action: close) {
                Text("OK")
                    .font(TotemFont.bodyStrong)
                    .foregroundStyle(theme.colors.primaryText)
                    .padding(.horizontal, 24)
                    .frame(minWidth: 96, minHeight: theme.space.minTouchFloor)
                    .background(theme.colors.primary, in: Capsule())
                    .frame(minHeight: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("OK") .accessibilityHint("Ferme les Réglages")
        }
        .padding(.leading, theme.space.cardPadding)
        .padding(.trailing, theme.space.gutter)
        .padding(.vertical, theme.space.iconGap)
        // Opaque : la liste passe dessous quand elle défile.
        .background(theme.colors.background)
    }

    private func close() {
        services.router.dismiss(.settings)
    }

    private func showRequestedRoute() {
        guard let route = services.router.takeRequestedSettingsRoute() else { return }
        selection = route.section
        path = route.subpage.map { [$0] } ?? []
        target = route.target
    }
}

/// Ligne de la barre latérale : carré de couleur, titre, et pour État le résumé des problèmes.
private struct SettingsSidebarRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let section: SettingsSection

    var body: some View {
        HStack(spacing: theme.space.grid) {
            SettingsIcon(systemImage: section.systemImage, tint: section.tint)
            Text(section.title)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
            Spacer(minLength: theme.space.iconGap)
            if section == .status, let summary = services.statusSummary.label {
                Text(summary)
                    .font(TotemFont.body)
                    .foregroundStyle(services.statusSummary.hasIssues ? theme.colors.warning : theme.colors.textMuted)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Icône d'entrée à la manière d'iPadOS : glyphe blanc dans un carré arrondi de la couleur de l'entrée.
struct SettingsIcon: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint, in: .rect(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Ligne qui mène à une sous-page, avec une valeur courte à droite si elle aide.
struct SettingsLink: View {
    let subpage: SettingsSubpage
    var value: String?

    var body: some View {
        NavigationLink(value: subpage) {
            if let value {
                LabeledContent(subpage.title, value: value)
            } else {
                Text(subpage.title)
            }
        }
    }
}

/// Page d'une entrée de la barre latérale.
private struct SettingsPage: View {
    let section: SettingsSection
    let target: SettingsTarget?

    var body: some View {
        switch section {
        case .status: ServiceStatusView()
        case .lights: LightsSettingsView()
        case .music: MusicSettingsView()
        case .automations: AutomationsSettingsView()
        case .energy: EnergySettingsView()
        case .calendar: CalendarSettingsView()
        case .daily: DailySettingsView()
        case .weather: WeatherSettingsView()
        case .trips: TripsSettingsView()
        case .sport: SportSettingsView()
        case .display: DisplaySettingsView()
        case .iPhone: IPhoneSettingsView()
        case .guests: GuestModeSettingsView(target: target)
        case .advanced: AdvancedSettingsView()
        }
    }
}

/// Sous-page, poussée dans la pile de l'entrée.
private struct SettingsSubpageView: View {
    let subpage: SettingsSubpage

    var body: some View {
        switch subpage {
        case .hueBridge: HueBridgeSettingsView()
        case .roomsScenes: RoomsScenesSettingsView()
        case .ambiance: AmbianceSettingsView()
        case .homeKit: HomeKitSettingsView()
        case .presence: PresenceSettingsView()
        case .work: WorkSettingsView()
        case .bins: BinsSettingsView()
        case .kitchen: TimerPresetsForm().toolbar { EditButton() }
        case .admin: AdminSettingsView()
        case .sharing: SharingSettingsView()
        case .waze: WazeSettingsView()
        case .notifications: PushSettingsView()
        case .iPhoneShortcuts: IPhoneShortcutsSettingsView()
        case .wakeAlarms: WakeAlarmsSettingsView()
        case .supabase: SupabaseSettingsView()
        case .signing: SigningSettingsView()
        case .journal: AutomationJournalView()
        case .sentMessages: SentMessagesView()
        }
    }
}

/// Interrupteur allumé en vert (`positif`) : la teinte du thème est blanche, et un interrupteur blanc sur fond blanc
/// ne dit plus s'il est allumé.
private struct SettingsToggleStyle: ToggleStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(theme.colors.positive)
    }
}
