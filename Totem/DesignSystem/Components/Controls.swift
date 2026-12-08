import SwiftUI

/// Pastille d'en-tête, en verre : un picto, une valeur lisible à 3 m, un complément. 64 pt de haut, rayon 22.
/// Plus de légende : le picto dit de quoi il s'agit (`caption` ne sert qu'à VoiceOver).
struct InfoPill: View {
    @Environment(\.theme) private var theme
    var caption: String?
    let value: String
    /// Complément sur une ligne, en texte secondaire.
    var detail: String?
    var systemImage: String?
    var valueTint: Color?
    /// Teinte du picto ; nil : couleurs du symbole (météo).
    var symbolTint: Color?
    /// Complément sur deux lignes : maximum au-dessus, minimum dessous.
    var range: (high: String, low: String)?
    /// Picto après la valeur (hors ligne).
    var trailingSymbol: String?
    /// Valeur en `corps` plutôt qu'en `valeur` (« maintenant »).
    var compactValue = false

    var body: some View {
        HStack(spacing: 0) {
            if let systemImage {
                symbol(systemImage)
                    .padding(.trailing, value.isEmpty ? 0 : theme.space.iconGap)
            }
            if !value.isEmpty {
                Text(value)
                    .font(compactValue ? TotemFont.body : TotemFont.value)
                    .tracking(compactValue ? 0 : theme.typography.valueTracking)
                    .foregroundStyle(valueTint ?? theme.colors.text)
                    .lineLimit(1)
            }
            if let trailingSymbol {
                Image(systemName: trailingSymbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.colors.textTertiary)
                    .padding(.leading, theme.space.iconGap)
            }
            if let range {
                VStack(alignment: .leading, spacing: 0) {
                    Text(range.high).foregroundStyle(theme.colors.text)
                    Text(range.low).foregroundStyle(theme.colors.textMuted)
                }
                .font(TotemFont.body.monospacedDigit())
                .lineLimit(1)
                .padding(.leading, theme.space.grid)
            } else if let detail {
                Text(detail)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
                    .padding(.leading, theme.space.grid)
            }
        }
        .padding(.horizontal, theme.space.cardPaddingCompact)
        .frame(minWidth: 64, minHeight: 64, maxHeight: 64)
        .glass(RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func symbol(_ name: String) -> some View {
        let image = Image(systemName: name).font(.system(size: 28, weight: .semibold))
        if let symbolTint {
            image.foregroundStyle(symbolTint)
        } else {
            image.symbolRenderingMode(.multicolor)
        }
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
