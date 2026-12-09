import SwiftUI
import UIKit

/// Carte des lampes de l'accueil, à la manière de l'app Maison (décision 029) : une ligne par pièce (icône, nom,
/// curseur de luminosité, interrupteur), puis les deux modes. La carte prend la hauteur de son contenu.
///
/// Le toucher sur l'interrupteur allume ou éteint la pièce ; l'état affiché suit la réponse optimiste du service,
/// sans attendre le pont. Le curseur règle la pièce de sa ligne. Au-delà de quatre pièces, un interrupteur général
/// discret s'ajoute dans l'en-tête, où montent aussi les modes. Les autres scènes sont à un appui long sur la carte
/// (ou sur la page Plan).
/// Une commande qui échoue s'affiche à la place des modes quelques secondes (`HueService.lastError`).
struct HomeLightsSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    @State private var showsScenes = false
    @State private var allSwitchGuard = HueAllSwitchGuard()
    @State private var mark: HomeModeMark?
    /// Compte les lancements de mode : seul le dernier relève l'état ou efface la marque.
    @State private var launches = 0
    /// Doigt sur un curseur : une erreur attend qu'il se lève pour remplacer les modes.
    @State private var isDraggingBrightness = false

    static let rowHeight: CGFloat = 60
    static let rowSpacing: CGFloat = 4
    static let controlHeight: CGFloat = 60

    var body: some View {
        let hue = services.hue
        if hue.connection == .notConfigured {
            HueNotPairedCard()
        } else {
            Card(padding: theme.space.cardPaddingCompact) {
                content(hue)
            }
            .contentShape(RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous))
            .onLongPressGesture(minimumDuration: 0.5) { showsScenes = true }
            .accessibilityAction(named: "Autres scènes") { showsScenes = true }
            .confirmationDialog("Scènes", isPresented: $showsScenes) {
                ForEach(otherScenes(hue)) { scene in
                    Button(sceneLabel(scene)) { activate(scene) }
                }
            }
            .onHomeReturnOrCover { showsScenes = false }
            #if DEBUG
            .task { await debugLaunchMode() }
            #endif
        }
    }

    @ViewBuilder
    private func content(_ hue: any HueService) -> some View {
        let settings = services.settings.value.hue
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: settings.homeRoomIds)
        let modes = HomeModeRules.modes(scenes: hue.scenes, chosen: settings.homeModeSceneIds, homeRooms: rooms)
        let nameWidth = RoomRow.nameWidth(rooms.map(\.name))

        let isLarge = HomeLightsFit.showsGeneralSwitch(roomCount: rooms.count)
        VStack(alignment: .leading, spacing: isLarge ? Self.rowSpacing : theme.space.grid) {
            if isLarge {
                // Au-delà de quatre pièces, les modes montent dans l'en-tête, à côté de l'interrupteur général :
                // une ligne de pièce de plus tient dans la carte.
                HStack(spacing: theme.space.grid) {
                    bottomLine(hue, modes: modes, showsBadge: false)
                    generalSwitch(hue)
                }
                .frame(height: Self.controlHeight)
            }
            RoomRowsLayout(rowHeight: Self.rowHeight, spacing: Self.rowSpacing) {
                if rooms.isEmpty {
                    ForEach(0..<2, id: \.self) { _ in Skeleton(height: Self.rowHeight) }
                }
                ForEach(rooms) { room in
                    RoomRow(room: room, nameWidth: nameWidth, isDragging: $isDraggingBrightness,
                            toggle: { toggle(room, on: $0) })
                }
                MoreRoomsRow(height: Self.rowHeight) { services.router.show(.plan) }
            }
            if !isLarge {
                HStack(spacing: theme.space.grid) {
                    bottomLine(hue, modes: modes, showsBadge: true)
                }
                .frame(height: Self.controlHeight)
            }
        }
    }

    /// Les modes, ou à leur place le problème en cours (commande en échec, pont injoignable).
    @ViewBuilder
    private func bottomLine(_ hue: any HueService, modes: [HueScene], showsBadge: Bool) -> some View {
        if let problem = problem(hue), !isDraggingBrightness {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.color(HomeTones.lights(hasProblem: true), allowed: allowedTones,
                                                    neutral: theme.colors.text))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if !modes.isEmpty {
            modeButtons(hue, modes: modes)
            if showsBadge { DemoBadgeIfNeeded(mode: hue.mode) }
        } else {
            Spacer(minLength: 0)
        }
    }

    /// Interrupteur général, au-delà de quatre pièces : discret, à droite des modes.
    private func generalSwitch(_ hue: any HueService) -> some View {
        let action = allSwitchGuard.shown(HueHomeRules.allSwitch(lights: hue.lights, rooms: hue.rooms,
                                                                chargerId: hue.chargerPlugId))
        return PowerSwitch(isOn: action == .allOff, tintHex: nil, label: "Toutes les lampes") { _ in
            if let action { switchAll(action) }
        }
        .disabled(action == nil || allSwitchGuard.isBusy)
        .accessibilityHint((action ?? .allOff).accessibilityHint)
    }

    /// Deux boutons de même largeur ; le mode en cours est en blanc plein.
    private func modeButtons(_ hue: any HueService, modes: [HueScene]) -> some View {
        HStack(spacing: theme.space.grid) {
            ForEach(modes) { scene in
                let isActive = HomeModeRules.isActive(mark, sceneId: scene.id, lights: hue.lights,
                                                      chargerId: hue.chargerPlugId)
                Button { activate(scene) } label: {
                    Text(scene.name)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ModeButtonStyle(isActive: isActive, height: Self.controlHeight))
                .accessibilityLabel("Mode \(scene.name)")
                .accessibilityAddTraits(isActive ? .isSelected : [])
                .accessibilityHint(scene.roomName.map { "Lance la scène \(scene.name) dans la pièce \($0)" } ?? "")
            }
        }
    }

    private func problem(_ hue: any HueService) -> String? {
        if let error = hue.lastError { return error }
        if case .unreachable = hue.connection { return "Pont injoignable" }
        return nil
    }

    /// Scènes de l'appui long : toutes, les pièces de l'accueil d'abord.
    private func otherScenes(_ hue: any HueService) -> [HueScene] {
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: services.settings.value.hue.homeRoomIds)
        let order = Dictionary(rooms.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return hue.scenes.enumerated().sorted { a, b in
            let ra = a.element.roomId.flatMap { order[$0] } ?? Int.max
            let rb = b.element.roomId.flatMap { order[$0] } ?? Int.max
            return (ra, a.offset) < (rb, b.offset)
        }.map(\.element)
    }

    private func sceneLabel(_ scene: HueScene) -> String {
        scene.roomName.map { "\(scene.name), \($0)" } ?? scene.name
    }

    /// Marque le mode tout de suite, puis attend que la file des commandes ait passé la scène (elle peut attendre
    /// plus de 2 s derrière d'autres gestes) : en cas d'échec la marque s'efface, sinon l'état des lampes est relevé
    /// une fois la scène installée.
    private func activate(_ scene: HueScene) {
        let hue = services.hue
        let clock = services.environment.clock
        launches += 1
        let launch = launches
        mark = HomeModeMark(sceneId: scene.id, roomId: scene.roomId, states: nil)
        let outcome = SceneOutcome()
        let task = hue.perform("Scène \(scene.name)") {
            do {
                try await hue.activateScene(scene.id)
            } catch {
                outcome.failed = !(error is CancellationError)
                throw error
            }
        }
        Task {
            await task.value
            guard launch == launches else { return }
            if outcome.failed {
                mark = nil
                return
            }
            try? await clock.sleep(for: HomeModeRules.settleDelay)
            guard launch == launches, let current = mark, current.states == nil else { return }
            let settled = HomeModeRules.settled(current, lights: hue.lights, chargerId: hue.chargerPlugId)
            // Scène remplacée dans la file par un geste plus récent qui a tout éteint : pas de mode à marquer.
            mark = settled.states?.values.contains(where: \.isOn) == true ? settled : nil
        }
    }

    private func switchAll(_ action: HueAllSwitch) {
        let hue = services.hue
        let guarded = allSwitchGuard
        let clock = services.environment.clock
        Task {
            await guarded.run(action, clock: clock) {
                switch action {
                case .allOff: await hue.perform("Tout éteindre") { try await hue.allOff() }.value
                case .allOn: await hue.perform("Tout allumer") { try await hue.allOn() }.value
                }
            }
        }
    }

    /// L'interrupteur dit où il veut aller : un double toucher rapide ne rallume pas ce qu'on vient d'éteindre.
    private func toggle(_ room: Room, on: Bool) {
        let hue = services.hue
        hue.perform("Pièce \(room.name)") { try await hue.setRoom(room.id, LightPatch(on: on)) }
    }

    #if DEBUG
    /// `-TotemLightsMode 1` : lance le premier mode au démarrage, pour capturer un mode marqué.
    private func debugLaunchMode() async {
        let index = UserDefaults.standard.integer(forKey: "TotemLightsMode")
        guard index > 0 else { return }
        try? await Task.sleep(for: .seconds(1))
        let hue = services.hue
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: services.settings.value.hue.homeRoomIds)
        let modes = HomeModeRules.modes(scenes: hue.scenes, chosen: services.settings.value.hue.homeModeSceneIds,
                                        homeRooms: rooms)
        if modes.indices.contains(index - 1) { activate(modes[index - 1]) }
    }
    #endif
}

/// Une pièce : rond de la couleur réelle de ses lampes, nom et état, curseur de luminosité, interrupteur.
/// La prise du chargeur ne compte ni dans l'état ni dans les commandes (décision 004).
private struct RoomRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    let room: Room
    let nameWidth: CGFloat
    @Binding var isDragging: Bool
    let toggle: (Bool) -> Void

    /// Largeur commune des noms, pour que les curseurs s'alignent : celle du plus long, 104 pt au plus (le curseur
    /// garde au moins 100 pt dans l'emplacement large).
    static func nameWidth(_ names: [String]) -> CGFloat {
        let font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        let widest = names.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return min(104, max(64, widest.rounded(.up) + 2))
    }

    var body: some View {
        let hue = services.hue
        let lights = HueHomeRules.shownLights(hue.lights(in: room.id), chargerId: hue.chargerPlugId)
        let state = hue.tileState(room.id)
        let litHex = lights.first(where: { $0.isOn && $0.colorHex != nil })?.colorHex
        let hex = litHex ?? LampTileState.warmWhiteHex
        let tint = Color(hexString: hex) ?? .white
        let brightness = HueSelection.roomBrightness(lights)
        let isOn = state.isLit
        let reachable = state != .unreachable
        HStack(spacing: theme.space.grid) {
            IconCircle(systemImage: symbol(state), fill: isOn ? tint : theme.materials.control,
                       foreground: iconColor(state, hex: hex), diameter: 40, glows: isOn)
            VStack(alignment: .leading, spacing: 0) {
                Text(room.name)
                    .font(TotemFont.bodyStrong)
                    .foregroundStyle(isOn ? theme.colors.text : theme.colors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(status(state, brightness: brightness))
                    .font(TotemFont.caption.monospacedDigit())
                    .foregroundStyle(theme.colors.textTertiary)
                    .lineLimit(1)
            }
            .frame(width: nameWidth, alignment: .leading)
            .accessibilityHidden(true)
            ThrottledSlider(value: isOn ? (brightness ?? 100) : 1, range: 1...100,
                            accessibilityLabel: "Luminosité de \(room.name)", isDragging: $isDragging) { value in
                let id = room.id
                hue.perform("Luminosité de \(room.name)") {
                    try await hue.setRoom(id, LightPatch(on: true, brightness: value))
                }
            }
            .disabled(!reachable || !lights.contains(where: \.supportsDimming))
            PowerSwitch(isOn: isOn, tintHex: hex, label: room.name, value: status(state, brightness: brightness),
                        action: toggle)
                .disabled(!reachable)
        }
        .frame(height: HomeLightsSection.rowHeight)
    }

    private func symbol(_ state: LampTileState) -> String {
        switch state {
        case .on, .partial: "lightbulb.fill"
        case .off: "lightbulb"
        case .unreachable: "lightbulb.slash"
        }
    }

    private func iconColor(_ state: LampTileState, hex: String) -> Color {
        switch state {
        case .on, .partial: theme.ink(for: hex)
        case .off: theme.colors.textTertiary
        case .unreachable: theme.colors.color(.alert, allowed: allowedTones, neutral: theme.colors.textMuted)
        }
    }

    private func status(_ state: LampTileState, brightness: Int?) -> String {
        switch state {
        case .on: brightness.map { "\($0)\u{202F}%" } ?? "Allumée"
        case .partial(let lit, let total): "\(lit) sur \(total)"
        case .off: "Éteinte"
        case .unreachable: "Injoignable"
        }
    }
}

/// Interrupteur marche et arrêt : un vrai `Toggle` (VoiceOver le lit comme un interrupteur) dessiné par
/// `RoomSwitchStyle`. La bascule suit l'état affiché, que la réponse optimiste du service change aussitôt ;
/// l'action reçoit l'état voulu, jamais un « inverse ».
struct PowerSwitch: View {
    let isOn: Bool
    /// Couleur de la pièce allumée ; nil : blanc.
    var tintHex: String?
    let label: String
    /// Ce que VoiceOver lit après le nom : « 52 % », « 3 sur 4 », « Injoignable ». Nil : allumée ou éteinte.
    var value: String?
    let action: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { action($0) })) {
            Text(label)
        }
        .toggleStyle(RoomSwitchStyle(tintHex: tintHex, spokenLabel: label))
        .accessibilityValue(value ?? (isOn ? "Allumée" : "Éteinte"))
    }
}

/// Rail de 54 x 32 à la manière d'iOS, de la couleur de la pièce quand elle est allumée (couleur de données, pas
/// d'état), dans une zone de toucher de 60 pt. Le libellé n'est pas dessiné : `spokenLabel` sert à VoiceOver
/// (`accessibilityLabel` ne prend une vue qu'à partir d'iOS 18).
struct RoomSwitchStyle: ToggleStyle {
    var tintHex: String?
    let spokenLabel: String

    func makeBody(configuration: Configuration) -> some View {
        RoomSwitch(configuration: configuration, tintHex: tintHex, spokenLabel: spokenLabel)
    }

    private struct RoomSwitch: View {
        @Environment(\.theme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        let tintHex: String?
        let spokenLabel: String

        var body: some View {
            let isOn = configuration.isOn
            let track = isOn ? (Color(hexString: tintHex) ?? theme.colors.primary) : theme.colors.track
            Button { configuration.isOn.toggle() } label: {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(track)
                    Circle()
                        .fill(theme.colors.knob)
                        .overlay(Circle().strokeBorder(Color.black.opacity(isOn ? 0.12 : 0), lineWidth: 1))
                        .frame(width: 28, height: 28)
                        .shadow(color: theme.knobShadow.color, radius: theme.knobShadow.radius, y: theme.knobShadow.y)
                        .padding(2)
                }
                .frame(width: 54, height: 32)
                .animation(.easeOut(duration: 0.15), value: isOn)
                .frame(width: 60, height: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.4)
            .accessibilityLabel(spokenLabel)
            .accessibilityRemoveTraits(.isButton)
            .accessibilityAddTraits(.isToggle)
        }
    }
}

/// Bouton de mode : aplat de contrôle, blanc plein quand le mode est en cours.
private struct ModeButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let isActive: Bool
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let fill: Color = isActive ? PrimaryButtonStyle.fill(theme: theme, isPressed: pressed, isEnabled: isEnabled)
            : (pressed ? theme.materials.controlPressed : theme.materials.control)
        configuration.label
            .font(TotemFont.bodyStrong)
            .foregroundStyle(isActive ? theme.colors.primaryText : theme.colors.text)
            .padding(.horizontal, theme.space.grid)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(isActive ? 0 : 0.10), lineWidth: 1))
            .contentShape(Capsule())
    }
}

/// Dernière ligne quand des pièces ne tiennent pas : le plan, où toutes les retrouver.
private struct MoreRoomsRow: View {
    @Environment(\.theme) private var theme
    let height: CGFloat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: theme.space.grid) {
                Image(systemName: "map.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: 40)
                Text("Autres pièces")
                    .font(TotemFont.bodyStrong)
                    .foregroundStyle(theme.colors.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.colors.textTertiary)
            }
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Autres pièces")
        .accessibilityHint("Ouvre le plan des lampes")
    }
}

/// Lignes de pièces : toutes à la mesure (la carte prend sa hauteur), puis celles qui tiennent dans la hauteur
/// donnée ; s'il en manque, la dernière vue (« Autres pièces ») prend la dernière place. Rien n'est rogné : ce qui
/// ne tient pas est posé hors de la carte.
private struct RoomRowsLayout: Layout {
    var rowHeight: CGFloat
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let count = max(1, subviews.count - 1)
        let height = HomeLightsFit.rowsHeight(count: count, height: proposal.height, rowHeight: rowHeight,
                                              spacing: spacing)
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let more = subviews.last else { return }
        let rows = subviews.dropLast()
        let capacity = HomeLightsFit.rowCapacity(height: bounds.height, rowHeight: rowHeight, spacing: spacing)
        let visible = HomeLightsFit.visibleRooms(count: rows.count, capacity: capacity)
        let hidden = CGPoint(x: bounds.maxX + 10_000, y: bounds.minY)
        let row = ProposedViewSize(width: bounds.width, height: rowHeight)
        for (offset, view) in rows.enumerated() {
            let y = bounds.minY + CGFloat(offset) * (rowHeight + spacing)
            view.place(at: offset < visible.shown ? CGPoint(x: bounds.minX, y: y) : hidden, anchor: .topLeading,
                       proposal: row)
        }
        let moreY = bounds.minY + CGFloat(visible.shown) * (rowHeight + spacing)
        more.place(at: visible.more > 0 ? CGPoint(x: bounds.minX, y: moreY) : hidden, anchor: .topLeading,
                   proposal: row)
    }
}

/// Pont pas encore relié : explication et accès aux Réglages.
struct HueNotPairedCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        Card {
            HStack(spacing: theme.space.grid) {
                Image(systemName: "lightbulb.slash")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityHidden(true)
                Text("Pont Hue pas encore relié")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(2)
                Spacer(minLength: theme.space.iconGap)
                Button("Relier le pont") { services.router.presentSettings(.hueBridge) }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                    .fixedSize()
                    .accessibilityHint("Ouvre les Réglages, Lumières, Pont Hue")
            }
        }
    }
}

/// Issue d'un lancement de scène, lue une fois la commande passée par la file.
@MainActor
private final class SceneOutcome {
    var failed = false
}
