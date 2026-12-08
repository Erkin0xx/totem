import SwiftUI

/// Accueil : pièces à allumer ou éteindre d'un toucher, luminosité de la pièce choisie,
/// scènes et « Tout éteindre ». Environ 608 x 300 pt.
struct HomeLightsSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selectedRoomId: Room.ID?

    static let tileHeight: CGFloat = 64
    static let gridSpacing: CGFloat = 10

    var body: some View {
        let hue = services.hue
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Lumières") {
                status(hue)
                DemoBadgeIfNeeded(mode: hue.mode)
            }
            if hue.connection == .notConfigured {
                notConfigured
            } else {
                content(hue)
            }
        }
    }

    @ViewBuilder
    private func status(_ hue: any HueService) -> some View {
        if let error = hue.lastError {
            Text(error)
                .font(TotemFont.status)
                .foregroundStyle(theme.colors.warning)
                .lineLimit(1)
        } else if case .unreachable = hue.connection {
            Label("Pont injoignable", systemImage: "exclamationmark.triangle.fill")
                .font(TotemFont.status)
                .foregroundStyle(theme.colors.warning)
        }
    }

    private var notConfigured: some View {
        HueNotPairedCard()
    }

    @ViewBuilder
    private func content(_ hue: any HueService) -> some View {
        let settings = services.settings.value.hue
        let rooms = HueSelection.homeRooms(hue.rooms, chosen: settings.homeRoomIds)
        let scenes = HueSelection.homeScenes(hue.scenes, chosen: settings.homeSceneIds)
        let selected = HueSelection.pick(selectedRoomId, in: rooms) { hue.isRoomOn($0.id) }

        roomGrid(hue, rooms: rooms, selected: selected)
        if let selected {
            RoomBrightnessRow(room: selected)
        }
        sceneRow(hue, scenes: scenes)
    }

    private func roomGrid(_ hue: any HueService, rooms: [Room], selected: Room?) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Self.gridSpacing), count: 3)
        let rows = max(1, min(2, Int((Double(rooms.count) / 3).rounded(.up))))
        let height = CGFloat(rows) * Self.tileHeight + CGFloat(rows - 1) * Self.gridSpacing
        return ScrollView(.vertical) {
            LazyVGrid(columns: columns, spacing: Self.gridSpacing) {
                if rooms.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in Skeleton(height: Self.tileHeight) }
                }
                ForEach(rooms) { room in
                    RoomTile(
                        room: room,
                        lights: hue.lights(in: room.id),
                        isSelected: room.id == selected?.id,
                        toggle: { toggle(room) },
                        select: { selectedRoomId = room.id }
                    )
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: height)
    }

    private func sceneRow(_ hue: any HueService, scenes: [HueScene]) -> some View {
        let showRooms = Set(scenes.map(\.roomId)).count > 1
        return HStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(scenes) { scene in
                        Button {
                            Task { try? await services.hue.activateScene(scene.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(scene.name)
                                    .lineLimit(1)
                                if showRooms, let room = scene.roomName {
                                    Text(room)
                                        .font(TotemFont.caption)
                                        .foregroundStyle(theme.colors.textMuted)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(SurfaceButtonStyle())
                        .accessibilityLabel("Scène \(scene.name)\(scene.roomName.map { ", \($0)" } ?? "")")
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            Button("Tout éteindre") {
                Task { try? await services.hue.allOff() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!hue.hasLightsToTurnOff)
            .accessibilityHint("Éteint toutes les lampes, sauf la prise du chargeur")
        }
        .frame(height: 56)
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

/// Tuile de pièce : la pastille de gauche bascule, le reste choisit la pièce du curseur.
private struct RoomTile: View {
    @Environment(\.theme) private var theme
    let room: Room
    let lights: [Light]
    let isSelected: Bool
    let toggle: () -> Void
    let select: () -> Void

    var body: some View {
        let lit = lights.filter(\.isOn)
        let isOn = !lit.isEmpty
        let reachable = lights.isEmpty || lights.contains(where: \.isReachable)
        let tint = lit.first(where: { $0.colorHex != nil })?.colorHex
        HStack(spacing: 0) {
            Button(action: toggle) {
                IconCircle(
                    systemImage: reachable ? (isOn ? "lightbulb.fill" : "lightbulb") : "lightbulb.slash",
                    fill: isOn ? (Color(hexString: tint) ?? theme.colors.primary) : theme.colors.tileOffIcon,
                    foreground: isOn ? (tint.map { theme.ink(for: $0) } ?? theme.colors.primaryText) : theme.colors.tileOffText,
                    glows: isOn
                )
                .frame(width: 68, height: HomeLightsSection.tileHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(HuePressStyle())
            .disabled(!reachable)
            .accessibilityLabel("\(room.name), \(status(lit: lit, reachable: reachable).lowercased())")
            .accessibilityHint(isOn ? "Toucher pour éteindre la pièce" : "Toucher pour allumer la pièce")

            Button(action: select) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(room.name)
                        .font(TotemFont.tileName)
                        .foregroundStyle(isOn ? theme.colors.text : theme.colors.tileOffText)
                        .lineLimit(1)
                    Text(status(lit: lit, reachable: reachable))
                        .font(TotemFont.status)
                        .foregroundStyle(reachable ? (isOn ? theme.colors.textMuted : theme.colors.tileOffText) : theme.colors.warning)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.trailing, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Régler la luminosité de \(room.name)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .frame(height: HomeLightsSection.tileHeight)
        .background(isOn ? theme.colors.tileOn : theme.colors.tileOff, in: .rect(cornerRadius: theme.shape.cardRadius))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: theme.shape.cardRadius).strokeBorder(theme.colors.primary, lineWidth: 2)
            }
        }
    }

    private func status(lit: [Light], reachable: Bool) -> String {
        guard reachable else { return "Injoignable" }
        guard !lit.isEmpty else { return lights.isEmpty ? "Aucune lampe" : "Éteinte" }
        let brightness = HueSelection.roomBrightness(lit).map { " · \($0) %" } ?? ""
        return lit.count == lights.count ? "Allumée\(brightness)" : "\(lit.count) sur \(lights.count)\(brightness)"
    }
}

/// Luminosité de la pièce choisie. Monter le curseur allume la pièce.
private struct RoomBrightnessRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let room: Room

    var body: some View {
        let lights = services.hue.lights(in: room.id)
        let brightness = HueSelection.roomBrightness(lights)
        let isOn = lights.contains(where: \.isOn)
        HStack(spacing: 14) {
            Text(room.name)
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)
            ThrottledSlider(value: isOn ? (brightness ?? 100) : 1, range: 1...100, accessibilityLabel: "Luminosité de \(room.name)") { value in
                let hue = services.hue
                let id = room.id
                Task { try? await hue.setRoom(id, LightPatch(on: true, brightness: value)) }
            }
            .disabled(brightness == nil)
            Text(isOn ? "\(brightness ?? 100) %" : "Éteinte")
                .font(TotemFont.bodyBold)
                .monospacedDigit()
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 64, alignment: .trailing)
        }
        .frame(height: 44)
    }
}

/// Appui : légère réduction, neutralisée si « Réduire les animations ».
struct HuePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
