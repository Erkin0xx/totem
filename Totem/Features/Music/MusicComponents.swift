import AVKit
import SwiftUI

/// Pochette, ou visuel de repli (dégradé tiré du titre) quand elle manque, fréquent en streaming.
struct MusicArtwork: View {
    @Environment(\.theme) private var theme
    let image: UIImage?
    let seed: String
    var colorHex: String?
    var side: CGFloat
    var symbol = "music.note"

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                let palette = ArtworkPalette.colors(for: seed, preferredHex: colorHex)
                LinearGradient(colors: [Color(rgb: palette.top), Color(rgb: palette.bottom)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: symbol)
                    .font(.system(size: side * 0.3, weight: .semibold))
                    .foregroundStyle(theme.colors.inkLight.opacity(0.85))
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: side > 120 ? theme.shape.cardRadius : theme.shape.controlRadius))
        .accessibilityHidden(true)
    }
}

extension Color {
    init(rgb: RGBColor) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

/// Précédent, lecture ou pause, suivant. Icônes 26, cibles de 60 pt au moins.
struct TransportControls: View {
    @Environment(\.theme) private var theme
    let music: any MusicService
    var prominent = false

    var body: some View {
        HStack(spacing: prominent ? 28 : 18) {
            button("backward.fill", "Morceau précédent") { await music.previous() }
            if prominent {
                Button {
                    Task { await (music.isPlaying ? music.pause() : music.play()) }
                } label: {
                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(theme.colors.primaryText)
                        .frame(width: 76, height: 76)
                        .background(theme.colors.primary, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(music.isPlaying ? "Pause" : "Lecture")
            } else {
                button(music.isPlaying ? "pause.fill" : "play.fill", music.isPlaying ? "Pause" : "Lecture") {
                    await (music.isPlaying ? music.pause() : music.play())
                }
            }
            button("forward.fill", "Morceau suivant") { await music.next() }
        }
        .frame(maxWidth: .infinity)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundStyle(theme.colors.text)
                .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Barre de progression et temps. Rafraîchie chaque seconde seulement pendant la lecture.
struct TrackProgress: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let music: any MusicService

    var body: some View {
        if music.isPlaying {
            TimelineView(.periodic(from: .now, by: 1)) { _ in content }
        } else {
            content
        }
    }

    private var content: some View {
        let format = FrenchFormat(time: services.environment.time)
        let item = music.nowPlaying
        let position = item?.position ?? 0
        return VStack(spacing: 6) {
            ProgressCapsule(fraction: progressRatio(position: position, duration: item?.duration))
            HStack {
                Text(format.trackTime(position))
                Spacer()
                Text(item?.duration.map { format.trackTime($0) } ?? "0:00")
            }
            .font(TotemFont.caption.monospacedDigit())
            .foregroundStyle(theme.colors.textMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progression")
        .accessibilityValue("\(format.trackTime(position)) sur \(item?.duration.map { format.trackTime($0) } ?? "0:00")")
    }
}

/// Pastille « Geneva prête » : verte si le Mac réglé est vu par Bonjour, grise sinon.
struct GenevaStatusPill: View {
    @Environment(\.theme) private var theme
    let visible: Bool
    let configured: Bool

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(visible ? theme.colors.positive : theme.colors.textMuted)
                .frame(width: 10, height: 10)
            Text(visible ? "Geneva prête" : (configured ? "Geneva absente" : "Mac à régler"))
                .font(TotemFont.bodyBold)
                .foregroundStyle(visible ? theme.colors.text : theme.colors.textMuted)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(theme.colors.surface, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(visible ? "Geneva prête" : (configured ? "Geneva introuvable sur le réseau" : "Nom du Mac à régler"))
    }
}

/// Bouton AirPlay : `AVRoutePickerView` aux couleurs du thème. Le choix de la sortie reste à iOS.
struct AirPlayButton: View {
    @Environment(\.theme) private var theme
    var diameter: CGFloat = 60
    var fill: Color?

    var body: some View {
        RoutePicker(tint: theme.colors.text, activeTint: theme.colors.accent)
            .frame(width: diameter, height: diameter)
            .background(fill ?? theme.colors.surface2, in: Circle())
            .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
    }
}

private struct RoutePicker: UIViewRepresentable {
    let tint: Color
    let activeTint: Color

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        view.backgroundColor = .clear
        view.accessibilityLabel = "Choisir la sortie audio"
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = UIColor(tint)
        view.activeTintColor = UIColor(activeTint)
    }
}

/// Message d'erreur bref, effacé au bout de 6 s.
@MainActor
@Observable
final class TransientMessage {
    private(set) var text: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    func show(_ error: any Error) {
        show(error.localizedDescription)
    }

    func show(_ message: String) {
        text = message
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.text = nil
        }
    }
}
