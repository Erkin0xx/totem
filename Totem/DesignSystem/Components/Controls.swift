import SwiftUI

/// Pilule d'en-tête : légende, grande valeur, détail.
struct InfoPill: View {
    @Environment(\.theme) private var theme
    let caption: String
    let value: String
    var detail: String?
    var systemImage: String?
    var valueTint: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption)
                .font(TotemFont.captionBold)
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(1)
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 20))
                }
                Text(value)
                    .font(TotemFont.pillValue)
                    .foregroundStyle(valueTint ?? theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let detail {
                Text(detail)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .frame(minWidth: 92, minHeight: 76, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous), role: .control)
        .accessibilityElement(children: .combine)
    }
}

/// Interrupteur dessiné : rail 54x32 dans une zone de 60x44.
struct TotemSwitchStyle: ToggleStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 8)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? theme.colors.positive : theme.colors.track)
                        .frame(width: 54, height: 32)
                    Circle()
                        .fill(theme.colors.knob)
                        .frame(width: 28, height: 28)
                        .shadow(color: theme.knobShadow.color, radius: theme.knobShadow.radius, y: theme.knobShadow.y)
                        .padding(2)
                }
                .frame(width: 60, height: 44)
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityValue(configuration.isOn ? "Activé" : "Désactivé")
    }
}

/// Curseur dessiné : rail 8, rempli `primary`. `onChange` à chaque mouvement, `onCommit` au relâcher.
/// Le geste démarre à l'horizontale pour ne pas voler le balayage vertical d'une liste.
struct TotemSlider: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var accessibilityLabel: String
    var onCommit: (Double) -> Void = { _ in }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - 28)
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(theme.colors.track).frame(height: 8)
                Capsule().fill(theme.colors.primary).frame(width: 14 + width * fraction, height: 8)
                Circle()
                    .fill(theme.colors.knob)
                    .frame(width: 28, height: 28)
                    .shadow(color: theme.knobShadow.color, radius: theme.knobShadow.radius, y: theme.knobShadow.y)
                    .offset(x: width * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        value = clamp(gesture.location.x, width: width)
                    }
                    .onEnded { gesture in
                        value = clamp(gesture.location.x, width: width)
                        onCommit(value)
                    }
            )
        }
        .frame(height: 44)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(Int(jsRound((value - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))) %")
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 10
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
            onCommit(value)
        }
    }

    private func clamp(_ x: CGFloat, width: CGFloat) -> Double {
        let fraction = min(1, max(0, (x - 14) / width))
        return range.lowerBound + fraction * (range.upperBound - range.lowerBound)
    }
}

/// Barre de progression capsule de 6 pt.
struct ProgressCapsule: View {
    @Environment(\.theme) private var theme
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.colors.track)
                Capsule().fill(theme.colors.primary).frame(width: proxy.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 6)
    }
}
