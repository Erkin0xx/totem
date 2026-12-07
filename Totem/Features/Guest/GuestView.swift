import SwiftUI

/// Écran Invité : Wi-Fi, deux scènes, lecteur simplifié, infos pratiques. Ni agenda, ni messages,
/// ni énergie, ni Réglages. Sortie par code.
struct GuestView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var isExiting = false

    var body: some View {
        let wifi = GuestWifi.current(services)
        let info = services.settings.value.screens.guestInfoText.nonEmptyTrimmed
        VStack(alignment: .leading, spacing: theme.space.section) {
            header
            HStack(alignment: .top, spacing: theme.space.column) {
                Card {
                    if let payload = wifi.payload {
                        VStack(alignment: .leading, spacing: 18) {
                            QRCodeView(payload: payload, side: 250)
                            WifiCredentials(wifi: wifi)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("Wi-Fi invités")
                            Text("Demande le code du Wi-Fi à ton hôte.")
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                }
                .frame(width: 330)
                .frame(maxHeight: .infinity, alignment: .top)

                VStack(spacing: 16) {
                    GuestScenesCard()
                    GuestPlayerCard()
                    if let info {
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionTitle("Infos pratiques")
                                Text(info)
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.colors.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, theme.space.screen)
        .padding(.vertical, 24)
        .overlay {
            if isExiting {
                GuestExitPanel { isExiting = false }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            TimelineView(.everyMinute) { context in
                let format = FrenchFormat(time: services.environment.time)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Bienvenue")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(theme.colors.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(format.longDate(context.date)), \(format.clock(context.date))")
                        .font(TotemFont.bodyBold.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer()
            CurrentWeatherPill()
            RoundIconButton(systemImage: "lock.fill", label: "Quitter le mode invité") {
                isExiting = true
            }
        }
    }
}

private struct GuestScenesCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var feedback: String?

    var body: some View {
        let hue = services.hue
        let scenes = GuestRules.scenes(hue.scenes, chosenIds: services.settings.value.screens.guestSceneIds)
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Lumières") { DemoBadgeIfNeeded(mode: hue.mode) }
                if scenes.isEmpty {
                    Text("Aucune ambiance disponible.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                } else {
                    HStack(spacing: 12) {
                        ForEach(scenes) { scene in
                            Button {
                                Task { await activate(scene) }
                            } label: {
                                Label(scene.name, systemImage: "sparkles")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                            .accessibilityLabel("Ambiance \(scene.name)")
                        }
                    }
                }
                if let feedback {
                    Text(feedback)
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.warning)
                }
            }
        }
    }

    private func activate(_ scene: HueScene) async {
        do {
            try await services.hue.activateScene(scene.id)
            feedback = nil
        } catch {
            feedback = error.localizedDescription
        }
    }
}

private struct GuestPlayerCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let music = services.music
        let item = music.nowPlaying
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Musique") { DemoBadgeIfNeeded(mode: music.mode) }
                HStack(spacing: 14) {
                    MusicArtwork(image: item?.artwork, seed: item?.title ?? "", colorHex: item?.colorHex, side: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.title ?? "Rien en lecture")
                            .font(TotemFont.tileName)
                            .foregroundStyle(theme.colors.text)
                            .lineLimit(1)
                        Text(item?.artist ?? " ")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    TransportControls(music: music)
                }
                VolumeControl(showsValue: false)
            }
        }
    }
}

/// Clavier de sortie. Le mode ne s'ouvre pas sans code ; la confirmation simple ne sert que si le
/// code a disparu du trousseau pendant le mode, pour ne jamais enfermer l'écran.
private struct GuestExitPanel: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var code = ""
    @State private var message: String?
    @State private var isChecking = false

    var body: some View {
        let handler = GuestModeHandler.current(services)
        ZStack {
            Color.black.opacity(0.75)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            Card(padding: 28) {
                VStack(spacing: 20) {
                    Text(handler?.requiresCode == true ? "Code de sortie" : "Quitter le mode invité ?")
                        .font(TotemFont.pageTitle)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityAddTraits(.isHeader)
                    if handler?.requiresCode == true, let handler {
                        dots
                        status(handler)
                        keypad(handler)
                    } else {
                        HStack(spacing: 14) {
                            Button("Annuler", action: close)
                                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                            Button("Quitter") { Task { await submit(handler) } }
                                .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(width: 400)
        }
    }

    private var dots: some View {
        HStack(spacing: 18) {
            ForEach(0..<GuestRules.exitCodeLength, id: \.self) { index in
                Circle()
                    .fill(index < code.count ? theme.colors.text : theme.colors.surface3)
                    .frame(width: 18, height: 18)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(code.count) chiffres saisis sur \(GuestRules.exitCodeLength)")
    }

    @ViewBuilder
    private func status(_ handler: GuestModeHandler) -> some View {
        let lockedFor = handler.exitGuard.lockRemaining(at: services.environment.clock.now)
        if lockedFor > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let remaining = Int(handler.exitGuard.lockRemaining(at: services.environment.clock.now).rounded(.up))
                Text(remaining > 0 ? "Trop d'essais. Réessaie dans \(remaining) s." : "Tu peux réessayer.")
                    .font(TotemFont.bodyBold.monospacedDigit())
                    .foregroundStyle(theme.colors.warning)
            }
        } else {
            Text(message ?? " ")
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.warning)
        }
    }

    private func keypad(_ handler: GuestModeHandler) -> some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "annuler", "0", "effacer"]
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 18), count: 3), spacing: 14) {
            ForEach(keys, id: \.self) { key in
                switch key {
                case "annuler":
                    Button("Annuler", action: close)
                        .font(TotemFont.bodyBold)
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(width: 84, height: 72)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                case "effacer":
                    Button {
                        if !code.isEmpty { code.removeLast() }
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.system(size: 24))
                            .foregroundStyle(theme.colors.textMuted)
                            .frame(width: 84, height: 72)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Effacer")
                default:
                    Button {
                        type(key, handler: handler)
                    } label: {
                        Text(key)
                            .font(.system(size: 30, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.colors.text)
                            .frame(width: 72, height: 72)
                            .background(theme.colors.surface2, in: Circle())
                            .frame(width: 84, height: 72)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isChecking)
                }
            }
        }
    }

    private func type(_ digit: String, handler: GuestModeHandler) {
        guard code.count < GuestRules.exitCodeLength else { return }
        code.append(digit)
        if code.count == GuestRules.exitCodeLength {
            Task { await submit(handler) }
        }
    }

    private func submit(_ handler: GuestModeHandler?) async {
        guard let handler else {
            try? await services.modes.deactivate(.guest)
            return
        }
        isChecking = true
        defer { isChecking = false }
        let outcome = await handler.attemptExit(code: code)
        code = ""
        switch outcome {
        case .accepted:
            close()
        case .rejected(let remaining):
            message = remaining == 1 ? "Code faux. Encore 1 essai." : "Code faux. Encore \(remaining) essais."
        case .locked:
            message = nil
        }
    }
}
