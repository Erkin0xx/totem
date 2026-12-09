import SwiftUI

/// Accueil, emplacement large : pièces à allumer ou éteindre d'un toucher, luminosité de la pièce choisie,
/// scènes et « Tout éteindre » ou « Tout allumer ». L'état se lit à la couleur des tuiles, pas à un texte.
/// Une commande qui échoue s'affiche à la place du curseur, quelques secondes (`HueService.lastError`).
struct HomeLightsSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    @State private var selectedRoomId: Room.ID?
    @State private var showsAllScenes = false
    @State private var allSwitchGuard = HueAllSwitchGuard()
    /// Doigt sur le curseur : une erreur attend qu'il se lève pour le remplacer.
    @State private var isDraggingBrightness = false

    /// Spécification, 5.6 : tuiles de 64 pt. Deux rangées, le curseur et les scènes tiennent dans une rangée de
    /// 300 pt de l'accueil (16 + 138 + 12 + 44 + 12 + 60 + 16 = 298).
    static let tileHeight: CGFloat = 64
    /// Trois colonnes dans l'emplacement large de 556 pt (spécification : environ 140 pt par tuile).
    static let tileMinWidth: CGFloat = 140
    static let tileSpacing: CGFloat = 10
    static let controlHeight: CGFloat = 60

    var body: some View {
        let hue = services.hue
        if hue.connection == .notConfigured {
            HueNotPairedCard()
        } else {
            // Remplissage compact : deux rangées de tuiles de 64 pt tiennent entières dans la rangée de 300 pt.
            Card(padding: theme.space.cardPaddingCompact) {
                content(hue)
            }
        }
    }

    @ViewBuilder
    private func content(_ hue: any HueService) -> some View {
        let settings = services.settings.value.hue
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: settings.homeRoomIds)
        let scenes = HueSelection.homeScenes(hue.scenes, chosen: settings.homeSceneIds)
        let selected = HueSelection.pick(selectedRoomId, in: rooms) { hue.isRoomOn($0.id) }

        VStack(alignment: .leading, spacing: theme.space.grid) {
            roomGrid(hue, rooms: rooms, selected: selected)
            if let problem = problem(hue), !isDraggingBrightness {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.color(HomeTones.lights(hasProblem: true), allowed: allowedTones,
                                                        neutral: theme.colors.text))
                    .lineLimit(1)
                    .frame(height: 44)
            } else if let selected {
                RoomBrightnessRow(room: selected, mode: hue.mode, isDragging: $isDraggingBrightness)
            }
            sceneRow(hue, scenes: scenes)
        }
    }

    private func problem(_ hue: any HueService) -> String? {
        if let error = hue.lastError { return error }
        if case .unreachable = hue.connection { return "Pont injoignable" }
        return nil
    }

    /// Autant de rangées entières que la carte en laisse ; s'il reste des pièces, la dernière place devient une
    /// tuile « +N » qui ouvre le plan, plutôt qu'un défilement que rien ne signale.
    private func roomGrid(_ hue: any HueService, rooms: [Room], selected: Room?) -> some View {
        GeometryReader { proxy in
            let count = rooms.isEmpty ? 3 : rooms.count
            let grid = HomeLightsFit.tileGrid(count: count, width: proxy.size.width, height: proxy.size.height,
                                              minWidth: Self.tileMinWidth, tileHeight: Self.tileHeight,
                                              spacing: Self.tileSpacing)
            let tiles = HomeLightsFit.visibleTiles(count: rooms.count, grid: grid)
            let columns = Array(repeating: GridItem(.flexible(), spacing: Self.tileSpacing), count: grid.columns)
            LazyVGrid(columns: columns, spacing: Self.tileSpacing) {
                if rooms.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in Skeleton(height: Self.tileHeight) }
                }
                ForEach(rooms.prefix(tiles.shown)) { room in
                    let lights = HueHomeRules.shownLights(hue.lights(in: room.id), chargerId: hue.chargerPlugId)
                    LampTile(
                        name: room.name,
                        state: hue.tileState(room.id),
                        colorHex: lights.first(where: { $0.isOn && $0.colorHex != nil })?.colorHex,
                        brightness: HueSelection.roomBrightness(lights.filter(\.isOn)),
                        isSelected: room.id == selected?.id,
                        height: Self.tileHeight,
                        toggle: { toggle(room) },
                        select: { selectedRoomId = room.id }
                    )
                }
                if tiles.more > 0 {
                    MoreRoomsTile(count: tiles.more, height: Self.tileHeight) { services.router.show(.plan) }
                }
            }
            .frame(height: grid.height, alignment: .top)
        }
        .frame(minHeight: Self.tileHeight, maxHeight: .infinity)
    }


    /// Les scènes qui tiennent entières, puis « … » qui les propose toutes si certaines manquent.
    private func sceneRow(_ hue: any HueService, scenes: [HueScene]) -> some View {
        let showRooms = Set(scenes.map(\.roomId)).count > 1
        return HStack(spacing: theme.space.grid) {
            SceneRowLayout(spacing: theme.space.grid) {
                ForEach(scenes) { scene in
                    Button(scene.name) { activate(scene) }
                        .lineLimit(1)
                        .fixedSize()
                        .buttonStyle(SurfaceButtonStyle(minHeight: Self.controlHeight))
                        .accessibilityLabel(sceneLabel(scene, showRooms: showRooms))
                }
                Button { showsAllScenes = true } label: {
                    Image(systemName: "ellipsis")
                }
                .buttonStyle(SurfaceButtonStyle(minHeight: Self.controlHeight))
                .accessibilityLabel("Toutes les scènes")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let action = allSwitchGuard.shown(HueHomeRules.allSwitch(lights: hue.lights, rooms: hue.rooms,
                                                                    chargerId: hue.chargerPlugId))
            Button((action ?? .allOff).title) {
                if let action { switchAll(action) }
            }
            .buttonStyle(PrimaryButtonStyle(minHeight: Self.controlHeight))
            .disabled(action == nil || allSwitchGuard.isBusy)
            .accessibilityHint((action ?? .allOff).accessibilityHint)
        }
        .frame(height: Self.controlHeight)
        .confirmationDialog("Scènes", isPresented: $showsAllScenes) {
            ForEach(scenes) { scene in
                Button(sceneLabel(scene, showRooms: showRooms)) { activate(scene) }
            }
        }
        .onHomeReturnOrCover { showsAllScenes = false }
    }

    private func activate(_ scene: HueScene) {
        let hue = services.hue
        if let roomId = scene.roomId { selectedRoomId = roomId }
        hue.perform("Scène") { try await hue.activateScene(scene.id) }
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

    private func sceneLabel(_ scene: HueScene, showRooms: Bool) -> String {
        "Scène \(scene.name)\(showRooms ? scene.roomName.map { ", \($0)" } ?? "" : "")"
    }

    /// Le toucher bascule la pièce et la désigne pour le curseur : on règle d'habitude ce qu'on vient d'allumer.
    private func toggle(_ room: Room) {
        let hue = services.hue
        selectedRoomId = room.id
        let patch = HueHomeRules.togglePatch(roomLights: hue.lights(in: room.id), chargerId: hue.chargerPlugId)
        hue.perform("Pièce \(room.name)") { try await hue.setRoom(room.id, patch) }
    }
}

/// Dernière tuile quand des pièces ne tiennent pas : leur nombre, et le plan où les retrouver.
private struct MoreRoomsTile: View {
    @Environment(\.theme) private var theme
    let count: Int
    let height: CGFloat
    let open: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
        Button(action: open) {
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: "map.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                Text("+\(count)")
                    .font(TotemFont.body.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Color.white.opacity(0.04), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(GlassPressStyle(shape: shape))
        .accessibilityLabel(count == 1 ? "Une autre pièce" : "\(count) autres pièces")
        .accessibilityHint("Ouvre le plan des lampes")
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

/// Luminosité de la pièce choisie, nommée à gauche du curseur. Monter le curseur allume la pièce.
private struct RoomBrightnessRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let room: Room
    var mode: ServiceMode = .live
    @Binding var isDragging: Bool

    var body: some View {
        let hue = services.hue
        let lights = HueHomeRules.shownLights(hue.lights(in: room.id), chargerId: hue.chargerPlugId)
        let brightness = HueSelection.roomBrightness(lights)
        let isOn = lights.contains(where: \.isOn)
        HStack(spacing: theme.space.grid) {
            // Largeur du nom seulement : le curseur prend le reste, même dans l'emplacement étroit.
            Text(room.name)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
            ThrottledSlider(value: isOn ? (brightness ?? 100) : 1, range: 1...100, accessibilityLabel: "Luminosité de \(room.name)",
                            isDragging: $isDragging) { value in
                let id = room.id
                hue.perform("Luminosité de \(room.name)") { try await hue.setRoom(id, LightPatch(on: true, brightness: value)) }
            }
            .disabled(brightness == nil)
            // Largeur de « 100 % » exactement : ni vide entre le curseur et la valeur, ni saut quand elle change.
            Text("100\u{202F}%")
                .hidden()
                .overlay(alignment: .trailing) {
                    Text(isOn ? "\(brightness ?? 100)\u{202F}%" : "--")
                }
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
            DemoBadgeIfNeeded(mode: mode)
        }
        .frame(height: 44)
    }
}

/// Rangée de scènes : celles qui tiennent entières, dans l'ordre ; la dernière vue (« … ») n'apparaît que s'il
/// en manque. Les scènes qui ne tiennent pas sont posées hors de la carte, jamais coupées.
private struct SceneRowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let more = subviews.last else { return }
        let scenes = subviews.dropLast()
        let widths = scenes.map { $0.sizeThatFits(.unspecified).width }
        let moreWidth = more.sizeThatFits(.unspecified).width
        let shown = HomeLightsFit.visibleScenes(widths: widths, available: bounds.width, spacing: spacing,
                                                moreWidth: moreWidth)
        var x = bounds.minX
        let hidden = CGPoint(x: bounds.maxX + 10_000, y: bounds.minY)
        for (offset, scene) in scenes.enumerated() {
            if offset < shown {
                scene.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: .unspecified)
                x += widths[offset] + spacing
            } else {
                scene.place(at: hidden, anchor: .topLeading, proposal: .unspecified)
            }
        }
        more.place(at: shown < widths.count ? CGPoint(x: x, y: bounds.minY) : hidden, anchor: .topLeading,
                   proposal: .unspecified)
    }
}
