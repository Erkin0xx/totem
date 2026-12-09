import SwiftUI

/// Écran Invité (maquette U4, en verre noir) : QR du Wi-Fi visible en permanence à gauche ; à droite deux scènes,
/// le lecteur simplifié et les infos pratiques. Ni agenda, ni messages, ni énergie, ni statut du jour, ni santé,
/// ni épargne, et rien ici ne mène à une page d'Erki. L'engrenage n'ouvre que la sortie, avec le code.
struct GuestView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var isExiting = DebugLaunch.opensGuestExit

    static let wifiPanelWidth: CGFloat = 340

    var body: some View {
        let info = services.settings.value.screens.guestInfoText.nonEmptyTrimmed
        FullScreenScaffold {
            GuestHeader { isExiting = true }
        } content: {
            HStack(alignment: .top, spacing: theme.space.gutter) {
                GuestWifiPanel()
                    .frame(width: Self.wifiPanelWidth)
                    .frame(maxHeight: .infinity)
                VStack(spacing: theme.space.gutter) {
                    GuestScenesRow()
                        .frame(maxHeight: .infinity)
                    GuestPlayerCard()
                        .frame(maxHeight: .infinity)
                    if let info {
                        GuestInfoCard(text: info)
                            .frame(maxHeight: .infinity)
                    }
                }
                .environment(\.cardFillsHeight, true)
            }
        }
        .overlay {
            if isExiting {
                GuestExitPanel { isExiting = false }
            }
        }
    }
}

/// « Mode invité », « Bienvenue » en grand ; l'heure, la météo et l'engrenage à droite.
private struct GuestHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let openExit: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: theme.space.grid) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MODE INVITÉ")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityHidden(true)
                Text("Bienvenue")
                    .font(TotemFont.displayLight)
                    .tracking(theme.typography.displayTracking)
                    .foregroundStyle(theme.colors.text)
                    .accessibilityLabel("Bienvenue, mode invité")
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: theme.space.grid)
            TimelineView(.everyMinute) { context in
                let format = FrenchFormat(time: services.environment.time)
                Text(format.clock(context.date))
                    .font(TotemFont.value)
                    .tracking(theme.typography.valueTracking)
                    .foregroundStyle(theme.colors.text)
                    .padding(.trailing, theme.space.iconGap)
                    .accessibilityLabel("Il est \(format.clock(context.date))")
            }
            CurrentWeatherPill()
            RoundIconButton(systemImage: "gearshape.fill", label: "Quitter le mode invité", diameter: 56,
                            action: openExit)
                .accessibilityHint("Demande le code à 4 chiffres")
        }
    }
}

/// QR du Wi-Fi invités, toujours affiché ; sans réseau réglé, une phrase pour demander à l'hôte.
private struct GuestWifiPanel: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let wifi = GuestWifi.current(services)
        Card(padding: 28) {
            VStack(spacing: theme.space.section) {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "wifi")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityHidden(true)
                    Text("Wi-Fi")
                        .font(TotemFont.title)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityAddTraits(.isHeader)
                }
                if let payload = wifi.payload {
                    QRCodeView(payload: payload, side: 240,
                               label: "QR code du Wi-Fi \(wifi.ssid), à viser avec l'appareil photo du téléphone")
                    VStack(spacing: theme.space.grid) {
                        field("Réseau", wifi.ssid)
                        field("Mot de passe", wifi.password?.nonEmptyTrimmed ?? "Aucun")
                    }
                } else {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 64, weight: .medium))
                        .foregroundStyle(theme.colors.textTertiary)
                        .accessibilityHidden(true)
                    Text("Demande le code du Wi-Fi à ton hôte.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
            Text(value)
                .font(TotemFont.title.monospacedDigit())
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Les deux scènes choisies dans les Réglages, en grands boutons. La dernière lancée porte un rond blanc.
private struct GuestScenesRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var activeId: String?
    @State private var feedback: String?
    /// Scène dont le lancement a échoué : le message reste sur sa carte, décochée.
    @State private var failedId: String?

    var body: some View {
        let hue = services.hue
        let scenes = GuestRules.scenes(hue.scenes, chosenIds: services.settings.value.screens.guestSceneIds)
        if scenes.isEmpty {
            Card {
                HStack(spacing: theme.space.grid) {
                    Image(systemName: "lightbulb.slash")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(theme.colors.textTertiary)
                        .accessibilityHidden(true)
                    Text("Aucune ambiance disponible.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
        } else {
            HStack(spacing: theme.space.gutter) {
                ForEach(scenes) { scene in
                    sceneButton(scene, isActive: scene.id == activeId, mode: hue.mode)
                }
            }
        }
    }

    private func sceneButton(_ scene: HueScene, isActive: Bool, mode: ServiceMode) -> some View {
        Button {
            Task { await activate(scene) }
        } label: {
            Card {
                VStack(alignment: .leading, spacing: theme.space.grid) {
                    HStack(alignment: .top) {
                        IconCircle(systemImage: isActive ? "checkmark" : "sparkles",
                                   fill: isActive ? theme.colors.primary : theme.materials.control,
                                   foreground: isActive ? theme.colors.primaryText : theme.colors.text,
                                   diameter: 44)
                        Spacer(minLength: theme.space.grid)
                        DemoBadgeIfNeeded(mode: mode)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scene.name)
                            .font(TotemFont.title)
                            .foregroundStyle(theme.colors.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if let feedback, scene.id == failedId {
                            Text(feedback)
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.warning)
                                .lineLimit(1)
                        } else if let room = scene.roomName {
                            Text(room)
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ambiance \(scene.name)" + (scene.roomName.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    /// Cochée tout de suite, décochée si la scène échoue.
    private func activate(_ scene: HueScene) async {
        let previous = activeId
        activeId = scene.id
        failedId = nil
        do {
            try await services.hue.activateScene(scene.id)
            feedback = nil
        } catch {
            if activeId == scene.id { activeId = previous }
            failedId = scene.id
            feedback = "Ambiance non lancée"
            Log.app.error("Invité : scène non lancée, \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Lecteur simplifié : pochette, titre, lecture ou pause, suivant, volume.
private struct GuestPlayerCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let music = services.music
        let item = music.nowPlaying
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(spacing: theme.space.group) {
                    MusicArtwork(image: item?.artwork, seed: item?.title ?? "", colorHex: item?.colorHex, side: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: theme.space.iconGap) {
                            Text(item?.title ?? "Rien en lecture")
                                .font(TotemFont.title)
                                .foregroundStyle(theme.colors.text)
                                .lineLimit(1)
                            DemoBadgeIfNeeded(mode: music.mode)
                        }
                        if let artist = item?.artist {
                            Text(artist)
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: theme.space.iconGap)
                    RoundIconButton(systemImage: music.isPlaying ? "pause.fill" : "play.fill",
                                    label: music.isPlaying ? "Pause" : "Lecture", kind: .primary, diameter: 60) {
                        Task { await (music.isPlaying ? music.pause() : music.play()) }
                    }
                    RoundIconButton(systemImage: "forward.fill", label: "Morceau suivant", kind: .secondary) {
                        Task { await music.next() }
                    }
                }
                VolumeControl(showsValue: false)
            }
        }
    }
}

/// Infos pratiques saisies par Erki (digicode, poubelles, numéro utile).
private struct GuestInfoCard: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Card(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityHidden(true)
                    Text("Infos pratiques")
                        .font(TotemFont.title)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityAddTraits(.isHeader)
                }
                Text(text)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.text)
                    .lineSpacing(4)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}
