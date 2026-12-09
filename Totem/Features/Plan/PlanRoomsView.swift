import SwiftUI

/// Vue Pièces de la page Plan (décision 031) : une grande carte par pièce, à la manière de l'app Maison et du centre
/// de contrôle. Jusqu'à trois pièces, les cartes sont côte à côte sur toute la hauteur ; au-delà, la liste des pièces
/// à gauche et la carte de la pièce choisie à droite. Rien ne défile sous un curseur vertical.
struct PlanRoomsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let launcher: SceneLauncher
    @Binding var panelLightId: Light.ID?
    @Binding var selectedEntryId: PlanRoomEntry.ID?

    var body: some View {
        let hue = services.hue
        let entries = PlanRules.entries(rooms: hue.rooms, lights: hue.lights, chargerId: hue.chargerPlugId)
        let layout = PlanRules.layout(entryCount: entries.count)
        Group {
            if entries.isEmpty {
                empty(hue.connection)
            } else {
                switch layout {
                case .columns:
                    HStack(alignment: .top, spacing: theme.space.gutter) {
                        ForEach(entries) { entry in
                            PlanRoomCard(entry: entry, layout: layout, launcher: launcher, panelLightId: $panelLightId)
                        }
                    }
                case .list:
                    let selected = HueSelection.pick(selectedEntryId, in: entries) { isLit($0, hue: hue) }
                    HStack(alignment: .top, spacing: theme.space.gutter) {
                        PlanRoomList(entries: entries, selectedId: selected?.id) { selectedEntryId = $0 }
                            .frame(width: 340)
                        if let selected {
                            PlanRoomCard(entry: selected, layout: layout, launcher: launcher,
                                         panelLightId: $panelLightId)
                                .id(selected.id)
                        }
                    }
                    // Le choix par défaut (la première pièce allumée) est retenu une fois montré : basculer les
                    // interrupteurs de la liste ne change pas la grande carte sous le doigt.
                    .task(id: selected?.id) {
                        if let selected, selectedEntryId != selected.id { selectedEntryId = selected.id }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Squelettes seulement pendant la première lecture du pont. Pont pas relié ou injoignable : la page le dit
    /// déjà (carte « Relier le pont », bandeau d'erreur). Pont lu sans pièce : le dire, plutôt qu'un chargement
    /// sans fin.
    @ViewBuilder
    private func empty(_ connection: HueConnection) -> some View {
        switch connection {
        case .connecting:
            HStack(spacing: theme.space.gutter) {
                ForEach(0..<2, id: \.self) { _ in
                    Card { Skeleton(height: 60).frame(maxHeight: .infinity, alignment: .top) }
                }
            }
        case .notConfigured, .unreachable:
            EmptyView()
        case .connected:
            Card {
                VStack(spacing: 6) {
                    Image(systemName: "lightbulb.2")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(theme.colors.textTertiary)
                    Text("Aucune pièce")
                        .font(TotemFont.title)
                        .foregroundStyle(theme.colors.textMuted)
                    Text("Les pièces et les lampes se créent dans l'app Hue.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textTertiary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func isLit(_ entry: PlanRoomEntry, hue: any HueService) -> Bool {
        PlanRules.lamps(of: entry, lights: hue.lights, rooms: hue.rooms, chargerId: hue.chargerPlugId)
            .contains(where: \.isOn)
    }
}

/// Ce qu'une pièce affiche : ses lampes, son état, sa couleur.
private struct PlanRoomSnapshot {
    let lamps: [Light]
    let state: LampTileState
    let brightness: Int?
    let tintHex: String

    @MainActor
    init(entry: PlanRoomEntry, hue: any HueService) {
        lamps = PlanRules.lamps(of: entry, lights: hue.lights, rooms: hue.rooms, chargerId: hue.chargerPlugId)
        state = HueHomeRules.tileState(lamps, chargerId: nil)
        brightness = HueSelection.roomBrightness(lamps)
        tintHex = lamps.first(where: { $0.isOn && $0.colorHex != nil })?.colorHex ?? LampTileState.warmWhiteHex
    }

    var status: String {
        PlanRules.roomStatus(state, brightness: brightness)
    }

    var symbol: String {
        switch state {
        case .on, .partial: "lightbulb.fill"
        case .off: "lightbulb"
        case .unreachable: "lightbulb.slash"
        }
    }
}

/// En-tête d'une pièce : rond de sa couleur réelle, nom et état.
private struct PlanRoomHeading: View {
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    let name: String
    let snapshot: PlanRoomSnapshot
    var symbol: String?
    var diameter: CGFloat = 44
    var nameFont = TotemFont.title
    /// En tête de carte : un titre pour VoiceOver, sans l'état quand l'interrupteur juste après le lit déjà.
    var isHeader = false
    var speaksStatus = true

    var body: some View {
        let isOn = snapshot.state.isLit
        HStack(spacing: theme.space.grid) {
            IconCircle(systemImage: symbol ?? snapshot.symbol, fill: isOn ? tint : theme.materials.control,
                       foreground: iconColor, diameter: diameter, glows: isOn)
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .font(nameFont)
                    .foregroundStyle(isOn ? theme.colors.text : theme.colors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(snapshot.status)
                    .font(TotemFont.body.monospacedDigit())
                    .foregroundStyle(snapshot.state == .unreachable ? alert : theme.colors.textTertiary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(speaksStatus ? snapshot.status : "")
        .accessibilityAddTraits(isHeader ? .isHeader : [])
    }

    private var tint: Color {
        Color(hexString: snapshot.tintHex) ?? .white
    }

    private var alert: Color {
        theme.colors.color(.alert, allowed: allowedTones, neutral: theme.colors.textMuted)
    }

    private var iconColor: Color {
        switch snapshot.state {
        case .on, .partial: theme.ink(for: snapshot.tintHex)
        case .off: theme.colors.textTertiary
        case .unreachable: alert
        }
    }
}

/// Grande carte d'une pièce : en-tête avec l'interrupteur, curseur vertical et scènes côte à côte, puis les lampes.
private struct PlanRoomCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let entry: PlanRoomEntry
    let layout: PlanRoomsLayout
    let launcher: SceneLauncher
    @Binding var panelLightId: Light.ID?

    @State private var showsOtherScenes = false

    var body: some View {
        let hue = services.hue
        let snapshot = PlanRoomSnapshot(entry: entry, hue: hue)
        Card {
            VStack(alignment: .leading, spacing: theme.space.section) {
                header(snapshot)
                if let room = entry.room {
                    HStack(spacing: theme.space.grid) {
                        slider(room, snapshot: snapshot)
                            .frame(width: PlanRules.sliderWidth(layout))
                        scenes(room, snapshot: snapshot)
                    }
                    .frame(maxHeight: .infinity)
                }
                PlanLampGrid(lamps: snapshot.lamps, maxRows: PlanRules.maxLampRows(layout),
                             fillsHeight: entry.room == nil, panelLightId: $panelLightId)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .onHomeReturnOrCover { showsOtherScenes = false }
    }

    private func header(_ snapshot: PlanRoomSnapshot) -> some View {
        HStack(spacing: theme.space.grid) {
            PlanRoomHeading(name: entry.name, snapshot: snapshot,
                            symbol: entry.room == nil ? "lightbulb.2" : nil, isHeader: true,
                            speaksStatus: entry.room == nil)
            Spacer(minLength: theme.space.iconGap)
            if let room = entry.room {
                PowerSwitch(isOn: snapshot.state.isLit, tintHex: snapshot.tintHex, label: room.name,
                            value: snapshot.status) { on in
                    // L'interrupteur dit où il veut aller : un double toucher ne rallume pas ce qu'on vient d'éteindre.
                    let hue = services.hue
                    hue.perform("Pièce \(room.name)") { try await hue.setRoom(room.id, LightPatch(on: on)) }
                }
                .disabled(snapshot.state == .unreachable)
            }
        }
        .frame(height: 52)
    }

    private func slider(_ room: Room, snapshot: PlanRoomSnapshot) -> some View {
        RoomBrightnessSlider(level: PlanRules.sliderLevel(isOn: snapshot.state.isLit, brightness: snapshot.brightness),
                             tintHex: snapshot.tintHex, roomName: room.name) { level in
            let hue = services.hue
            hue.perform("Luminosité de \(room.name)") {
                try await hue.setRoom(room.id, hue.roomBrightnessPatch(room.id, level: level))
            }
        }
        .disabled(snapshot.state == .unreachable || !snapshot.lamps.contains(where: \.supportsDimming))
    }

    @ViewBuilder
    private func scenes(_ room: Room, snapshot: PlanRoomSnapshot) -> some View {
        let hue = services.hue
        let settings = services.settings.value.hue
        let homeRooms = HueSelection.homeRooms(hue.rooms, chosen: settings.homeRoomIds)
        let modes = HomeModeRules.modes(scenes: hue.scenes, chosen: settings.homeModeSceneIds, homeRooms: homeRooms)
        let split = PlanRules.scenes(roomId: room.id, scenes: hue.scenes, modes: modes)
        VStack(spacing: theme.space.grid) {
            if split.featured.isEmpty {
                noScenes
            }
            ForEach(split.featured) { scene in
                sceneButton(scene)
            }
            // Une seule scène : la seconde place lit la luminosité en grand plutôt qu'un bouton géant.
            if split.featured.count == 1 && split.others.isEmpty {
                readout(snapshot)
            }
            if !split.others.isEmpty {
                Button { showsOtherScenes = true } label: {
                    // Étroit (trois pièces côte à côte) : l'ellipse et le compte seuls, plutôt qu'un texte coupé.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: theme.space.grid) {
                            moreSymbol
                            Text(split.others.count == 1 ? "1 autre scène" : "\(split.others.count) autres scènes")
                                .lineLimit(1)
                                .fixedSize()
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.colors.textTertiary)
                        }
                        HStack(spacing: theme.space.iconGap) {
                            moreSymbol
                            Text("\(split.others.count)")
                                .monospacedDigit()
                                .fixedSize()
                            Spacer(minLength: 0)
                        }
                    }
                }
                .buttonStyle(PlanSceneButtonStyle(isActive: false, padding: 10))
                .frame(height: 64)
                .accessibilityLabel(split.others.count == 1 ? "1 autre scène" : "\(split.others.count) autres scènes")
                .accessibilityHint("Montre les autres scènes de la pièce \(room.name)")
                .confirmationDialog("Scènes, \(room.name)", isPresented: $showsOtherScenes) {
                    ForEach(split.others) { scene in
                        Button(scene.name) { activate(scene) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sceneButton(_ scene: HueScene) -> some View {
        let hue = services.hue
        let isActive = launcher.isActive(scene, lights: hue.lights, chargerId: hue.chargerPlugId)
        return Button { activate(scene) } label: {
            PlanSceneLabel(name: scene.name, isActive: isActive)
        }
        .buttonStyle(PlanSceneButtonStyle(isActive: isActive, padding: 0))
        .accessibilityLabel("Scène \(scene.name)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityHint(scene.roomName.map { "Lance la scène dans la pièce \($0)" } ?? "")
    }

    private var moreSymbol: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 20, weight: .semibold))
            .frame(width: 44, height: 44)
            .background(Color.white.opacity(0.10), in: Circle())
    }

    private func readout(_ snapshot: PlanRoomSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: snapshot.state.isLit ? "sun.max" : "sun.min")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.06), in: Circle())
            Spacer(minLength: theme.space.grid)
            Text(snapshot.status)
                .font(TotemFont.value.monospacedDigit())
                .foregroundStyle(snapshot.state.isLit ? theme.colors.text : theme.colors.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("Luminosité")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textTertiary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.materials.panelNested,
                    in: RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
            .strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        // L'en-tête de la carte dit déjà l'état à VoiceOver.
        .accessibilityHidden(true)
    }

    private var noScenes: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.colors.textTertiary)
            Text("Aucune scène")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
            Text("À créer dans l'app Hue")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textTertiary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.materials.panelNested,
                    in: RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func activate(_ scene: HueScene) {
        launcher.activate(scene, hue: services.hue, clock: services.environment.clock)
    }
}

/// Contenu d'un bouton de scène : en tuile (picto en haut, nom en bas, comme les scènes de l'app Maison) quand
/// la hauteur le permet, sinon sur une ligne.
private struct PlanSceneLabel: View {
    @Environment(\.theme) private var theme
    let name: String
    let isActive: Bool

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 0) {
                symbol
                Spacer(minLength: theme.space.grid)
                Text(name)
                    .font(TotemFont.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 112, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: theme.space.grid) {
                symbol
                Text(name)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var symbol: some View {
        Image(systemName: PlanRules.sceneSymbol(name))
            .font(.system(size: 20, weight: .semibold))
            .frame(width: 44, height: 44)
            .background(isActive ? Color.black.opacity(0.08) : Color.white.opacity(0.10), in: Circle())
    }
}

/// Tuiles des lampes d'une pièce. Au-delà de `maxRows` lignes, la grille défile dans sa carte (panneau immobile :
/// le flou n'est pas recalculé).
private struct PlanLampGrid: View {
    @Environment(\.theme) private var theme
    let lamps: [Light]
    let maxRows: Int
    /// « Autres lampes » n'a ni curseur ni scènes : la grille prend toute la carte.
    let fillsHeight: Bool
    @Binding var panelLightId: Light.ID?

    @State private var width: CGFloat = 0

    static let tileHeight: CGFloat = 104

    var body: some View {
        let spacing = theme.space.grid
        let columns = PlanRules.lampColumns(width: width, spacing: spacing)
        let rows = PlanRules.lampRows(count: lamps.count, columns: columns)
        let shownRows = min(rows, maxRows)
        let height = CGFloat(shownRows) * Self.tileHeight + CGFloat(max(0, shownRows - 1)) * spacing
        VStack(alignment: .leading, spacing: theme.space.iconGap) {
            HStack {
                CardLabel(lamps.count == 1 ? "1 lampe" : "\(lamps.count) lampes")
                Spacer(minLength: theme.space.iconGap)
                if !lamps.isEmpty {
                    Text(PlanHint.lampTiles)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textTertiary)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                }
            }
            if lamps.isEmpty {
                Text("Aucune lampe dans cette pièce")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            } else if rows > maxRows || fillsHeight {
                ScrollView {
                    grid(columns: columns, spacing: spacing)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: fillsHeight ? .infinity : height)
            } else {
                grid(columns: columns, spacing: spacing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func grid(columns: Int, spacing: CGFloat) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns),
                  spacing: spacing) {
            ForEach(lamps) { lamp in
                PlanLampTile(light: lamp, isPanelPresented: Binding(
                    get: { panelLightId == lamp.id },
                    set: { if !$0, panelLightId == lamp.id { panelLightId = nil } }
                )) {
                    panelLightId = lamp.id
                }
                .frame(height: Self.tileHeight)
            }
        }
    }
}

/// Tuile carrée d'une lampe, à la manière de l'app Maison : de sa couleur réelle quand elle est allumée (couleur de
/// données, décision 019 point 8), en aplat sinon. Toucher : allumer ou éteindre ; appui long : son réglage.
private struct PlanLampTile: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    let light: Light
    @Binding var isPanelPresented: Bool
    let openPanel: () -> Void

    @State private var isPressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: light.symbolName)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(height: 30)
            Spacer(minLength: 4)
            Text(light.name)
                .font(TotemFont.bodyStrong)
                .foregroundStyle(nameColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(light.statusText)
                .font(TotemFont.caption.monospacedDigit())
                .foregroundStyle(statusColor)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill, in: shape)
        .overlay {
            if isPressed { shape.fill(theme.materials.pressedVeil) }
        }
        .overlay {
            if isPanelPresented {
                shape.strokeBorder(theme.colors.primary, lineWidth: 2)
            } else if !isLit {
                shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            }
        }
        .contentShape(shape)
        .onTapGesture { tap() }
        .onLongPressGesture(minimumDuration: 0.45) {
            openPanel()
        } onPressingChanged: { pressing in
            isPressed = pressing
        }
        .popover(isPresented: $isPanelPresented) {
            LampControlPanel(lightId: light.id)
                .presentationBackground(theme.colors.elevated)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(light.name)
        .accessibilityValue(light.statusText)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(light.isReachable ? (light.isOn ? "Toucher pour éteindre" : "Toucher pour allumer")
                                             : "Ouvre le réglage de la lampe")
        .accessibilityAction { tap() }
        .accessibilityAction(named: "Régler") { openPanel() }
    }

    private func tap() {
        switch PlanRules.tap(light, chargerId: services.hue.chargerPlugId) {
        case .openPanel:
            openPanel()
        case .send(let patch):
            let hue = services.hue
            let id = light.id
            hue.perform("Lampe \(light.name)") { try await hue.setLight(id, patch) }
        }
    }

    private var isLit: Bool {
        light.isOn && light.isReachable
    }

    private var hex: String {
        light.colorHex ?? LampTileState.warmWhiteHex
    }

    private var fill: Color {
        isLit ? (Color(hexString: hex) ?? theme.colors.primary) : theme.materials.control
    }

    private var alert: Color {
        theme.colors.color(.alert, allowed: allowedTones, neutral: theme.colors.textMuted)
    }

    private var iconColor: Color {
        if !light.isReachable { return alert }
        return isLit ? theme.ink(for: hex) : theme.colors.textTertiary
    }

    private var nameColor: Color {
        isLit ? theme.ink(for: hex) : theme.colors.textMuted
    }

    private var statusColor: Color {
        if !light.isReachable { return alert }
        return isLit ? theme.ink(for: hex).opacity(0.7) : theme.colors.textTertiary
    }
}

/// Liste des pièces, au-delà de trois : un toucher choisit la pièce de la grande carte, l'interrupteur reste sur
/// chaque ligne.
private struct PlanRoomList: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let entries: [PlanRoomEntry]
    let selectedId: PlanRoomEntry.ID?
    let select: (PlanRoomEntry.ID) -> Void

    @State private var height: CGFloat = 0

    var body: some View {
        let hue = services.hue
        let rowHeight = PlanRules.listRowHeight(available: height, count: entries.count, spacing: 4)
        Card(padding: theme.space.cardPaddingCompact) {
            // Panneau immobile : la liste peut y défiler sans recalculer le flou.
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(entries) { entry in
                        row(entry, snapshot: PlanRoomSnapshot(entry: entry, hue: hue))
                            .frame(height: rowHeight)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
    }

    private func row(_ entry: PlanRoomEntry, snapshot: PlanRoomSnapshot) -> some View {
        let isSelected = entry.id == selectedId
        let shape = RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
        return HStack(spacing: theme.space.grid) {
            Button { select(entry.id) } label: {
                HStack {
                    PlanRoomHeading(name: entry.name, snapshot: snapshot,
                                  symbol: entry.room == nil ? "lightbulb.2" : nil, diameter: 40,
                                  nameFont: TotemFont.bodyStrong)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint("Montre la pièce à droite")
            if let room = entry.room {
                PowerSwitch(isOn: snapshot.state.isLit, tintHex: snapshot.tintHex, label: room.name,
                            value: snapshot.status) { on in
                    let hue = services.hue
                    hue.perform("Pièce \(room.name)") { try await hue.setRoom(room.id, LightPatch(on: on)) }
                }
                .disabled(snapshot.state == .unreachable)
            }
        }
        .padding(.leading, theme.space.grid)
        .padding(.trailing, 4)
        .background { if isSelected { shape.fill(theme.materials.control) } }
        .overlay { if isSelected { shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1) } }
    }
}
