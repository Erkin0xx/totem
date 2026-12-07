import SwiftUI

/// Provisoire (socle) : pièces à allumer ou éteindre, scènes, tout éteindre. Le lot Hue la remplace.
struct HomeLightsSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let hue = services.hue
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Pièces") { DemoBadgeIfNeeded(mode: hue.mode) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: theme.space.grid), count: 3), spacing: theme.space.grid) {
                ForEach(hue.rooms) { room in
                    RoomTile(room: room, isOn: hue.isRoomOn(room.id)) {
                        Task { try? await hue.setRoom(room.id, LightPatch(on: !hue.isRoomOn(room.id))) }
                    }
                }
            }
            HStack(spacing: 10) {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(hue.scenes) { scene in
                            Button(scene.name) {
                                Task { try? await hue.activateScene(scene.id) }
                            }
                            .buttonStyle(SurfaceButtonStyle())
                        }
                    }
                }
                .scrollIndicators(.hidden)
                Button("Tout éteindre") {
                    Task { try? await hue.allOff() }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}

private struct RoomTile: View {
    @Environment(\.theme) private var theme
    let room: Room
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                IconCircle(systemImage: isOn ? "lightbulb.fill" : "lightbulb",
                           fill: isOn ? theme.colors.primary : theme.colors.tileOffIcon,
                           foreground: isOn ? theme.colors.primaryText : theme.colors.tileOffText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(room.name)
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                    Text(isOn ? "Allumée" : "Éteinte")
                        .font(TotemFont.status)
                        .foregroundStyle(isOn ? theme.colors.textMuted : theme.colors.tileOffText)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 76)
            .background(isOn ? theme.colors.tileOn : theme.colors.tileOff, in: .rect(cornerRadius: theme.shape.cardRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(room.name), \(isOn ? "allumée" : "éteinte")")
        .accessibilityHint("Toucher pour \(isOn ? "éteindre" : "allumer")")
    }
}
