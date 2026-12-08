import SwiftUI

/// Accueil, emplacement large : pièces à allumer ou éteindre d'un toucher, luminosité de la pièce choisie,
/// scènes et « Tout éteindre ». L'état se lit à la couleur des tuiles, pas à un texte.
struct HomeLightsSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selectedRoomId: Room.ID?

    static let tileHeight: CGFloat = 60
    static let controlHeight: CGFloat = 52

    var body: some View {
        let hue = services.hue
        if hue.connection == .notConfigured {
            HueNotPairedCard()
        } else {
            Card {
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
            if let problem = problem(hue) {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.warning)
                    .lineLimit(1)
                    .frame(height: 44)
            } else if let selected {
                RoomBrightnessRow(room: selected, mode: hue.mode)
            }
            sceneRow(hue, scenes: scenes)
        }
    }

    private func problem(_ hue: any HueService) -> String? {
        if let error = hue.lastError { return error }
        if case .unreachable = hue.connection { return "Pont injoignable" }
        return nil
    }

    private func roomGrid(_ hue: any HueService, rooms: [Room], selected: Room?) -> some View {
        let columns = [GridItem(.adaptive(minimum: 150), spacing: theme.space.grid)]
        return ScrollView(.vertical) {
            LazyVGrid(columns: columns, spacing: theme.space.grid) {
                if rooms.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in Skeleton(height: Self.tileHeight) }
                }
                ForEach(rooms) { room in
                    let lights = hue.lights(in: room.id)
                    LampTile(
                        name: room.name,
                        state: Self.state(lights),
                        colorHex: lights.first(where: { $0.isOn && $0.colorHex != nil })?.colorHex,
                        brightness: HueSelection.roomBrightness(lights.filter(\.isOn)),
                        isSelected: room.id == selected?.id,
                        height: Self.tileHeight,
                        toggle: { toggle(room) },
                        select: { selectedRoomId = room.id }
                    )
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(minHeight: Self.tileHeight, maxHeight: .infinity)
    }

    static func state(_ lights: [Light]) -> LampTileState {
        guard lights.isEmpty || lights.contains(where: \.isReachable) else { return .unreachable }
        let lit = lights.filter(\.isOn).count
        if lit == 0 { return .off }
        return lit == lights.count ? .on : .partial(lit: lit, total: lights.count)
    }

    private func sceneRow(_ hue: any HueService, scenes: [HueScene]) -> some View {
        let showRooms = Set(scenes.map(\.roomId)).count > 1
        return HStack(spacing: theme.space.grid) {
            ScrollView(.horizontal) {
                HStack(spacing: theme.space.grid) {
                    ForEach(scenes) { scene in
                        Button(scene.name) {
                            Task { try? await services.hue.activateScene(scene.id) }
                        }
                        .lineLimit(1)
                        .buttonStyle(SurfaceButtonStyle(minHeight: Self.controlHeight))
                        .accessibilityLabel("Scène \(scene.name)\(showRooms ? scene.roomName.map { ", \($0)" } ?? "" : "")")
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            Button("Tout éteindre") {
                Task { try? await services.hue.allOff() }
            }
            .buttonStyle(PrimaryButtonStyle(minHeight: Self.controlHeight))
            .disabled(!hue.hasLightsToTurnOff)
            .accessibilityHint("Éteint toutes les lampes, sauf la prise du chargeur")
        }
        .frame(height: Self.controlHeight)
    }

    private func toggle(_ room: Room) {
        let hue = services.hue
        let patch = LightPatch(on: !hue.isRoomOn(room.id))
        Task { try? await hue.setRoom(room.id, patch) }
    }
}

/// Pont pas encore relié : explication et accès aux Réglages.
struct HueNotPairedCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        Card {
            HStack(spacing: 12) {
                Text("Le pont Hue n'est pas encore relié. Rubrique Pont Hue des Réglages.")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
                Spacer(minLength: 8)
                Button("Ouvrir les Réglages") { services.router.present(.settings) }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
            }
        }
    }
}

/// Luminosité de la pièce choisie. Monter le curseur allume la pièce.
private struct RoomBrightnessRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let room: Room
    var mode: ServiceMode = .live

    var body: some View {
        let lights = services.hue.lights(in: room.id)
        let brightness = HueSelection.roomBrightness(lights)
        let isOn = lights.contains(where: \.isOn)
        // Le nom de la pièce n'est pas répété : l'anneau de la tuile choisie suffit.
        HStack(spacing: theme.space.grid) {
            ThrottledSlider(value: isOn ? (brightness ?? 100) : 1, range: 1...100, accessibilityLabel: "Luminosité de \(room.name)") { value in
                let hue = services.hue
                let id = room.id
                Task { try? await hue.setRoom(id, LightPatch(on: true, brightness: value)) }
            }
            .disabled(brightness == nil)
            Text(isOn ? "\(brightness ?? 100)\u{202F}%" : "--")
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 64, alignment: .trailing)
                .accessibilityHidden(true)
            DemoBadgeIfNeeded(mode: mode)
        }
        .frame(height: 44)
    }
}
