import SwiftUI

/// Envoie les valeurs d'un curseur au plus toutes les 250 ms ; la dernière part au relâcher.
@MainActor
final class ThrottledSender {
    private var send: @MainActor (Int) -> Void = { _ in }
    private var throttle: HueThrottle<Int>?

    /// `send` est repris à chaque appel : la vue peut avoir changé de cible depuis le début du geste.
    func call(_ value: Int, clock: any AppClock, send: @escaping @MainActor (Int) -> Void) {
        self.send = send
        if throttle == nil {
            throttle = HueThrottle(interval: 0.25, clock: clock) { [weak self] value in
                self?.send(value)
            }
        }
        throttle?.call(value)
    }

    func flush() {
        throttle?.flush()
    }
}

/// Curseur de valeur entière relié au service par un throttle. Pendant le geste, il affiche sa propre
/// valeur ; au relâcher il reprend celle du service (déjà à jour grâce à la réponse optimiste).
struct ThrottledSlider: View {
    @Environment(AppServices.self) private var services
    let value: Int
    let range: ClosedRange<Int>
    var reversed = false
    let accessibilityLabel: String
    /// Vrai tant que le doigt est sur le curseur.
    var isDragging: Binding<Bool>?
    let send: @MainActor (Int) -> Void

    @State private var draft: Double?
    @State private var sender = ThrottledSender()

    var body: some View {
        let clock = services.environment.clock
        return TotemSlider(
            value: Binding(
                get: { draft ?? position(of: value) },
                set: { newValue in
                    if draft == nil { isDragging?.wrappedValue = true }
                    draft = newValue
                    sender.call(self.value(at: newValue), clock: clock, send: send)
                }
            ),
            range: Double(range.lowerBound)...Double(range.upperBound),
            accessibilityLabel: accessibilityLabel
        ) { final in
            sender.call(self.value(at: final), clock: clock, send: send)
            sender.flush()
            draft = nil
            isDragging?.wrappedValue = false
        }
    }

    private func position(of value: Int) -> Double {
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        return Double(reversed ? range.upperBound + range.lowerBound - clamped : clamped)
    }

    private func value(at position: Double) -> Int {
        let rounded = Int(position.rounded())
        return reversed ? range.upperBound + range.lowerBound - rounded : rounded
    }
}

extension Light {
    var statusText: String {
        if !isReachable { return "Injoignable" }
        guard isOn else { return "Éteinte" }
        if let activeEffect { return activeEffect.label }
        return supportsDimming ? "\(brightness) %" : "Allumée"
    }

    var symbolName: String {
        if !isReachable { return "lightbulb.slash" }
        if !supportsDimming && !supportsColor && !supportsTemperature { return isOn ? "powerplug.fill" : "powerplug" }
        return isOn ? "lightbulb.fill" : "lightbulb"
    }

    var accessibilitySummary: String {
        "\(name), \(statusText.lowercased())"
    }
}

/// Réglage complet d'une lampe : allumage, luminosité, couleurs, température de blanc, effets annoncés.
struct LampControlPanel: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let lightId: Light.ID

    var body: some View {
        let hue = services.hue
        VStack(alignment: .leading, spacing: 18) {
            if let light = hue.light(lightId) {
                // La prise du chargeur n'a ici que son état : seule la règle de charge la commande (décision 004).
                let isCharger = light.id == hue.chargerPlugId
                header(light)
                if !light.isReachable {
                    Text("La lampe ne répond pas au pont. Vérifie qu'elle est alimentée.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.warning)
                }
                if isCharger {
                    Text("Prise du chargeur de l'iPad : seule la règle de charge l'allume ou l'éteint.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
                if light.supportsDimming && !isCharger {
                    section("Luminosité", trailing: "\(light.brightness) %") {
                        ThrottledSlider(value: light.brightness, range: 1...100, accessibilityLabel: "Luminosité de \(light.name)") { value in
                            send(LightPatch(on: true, brightness: value))
                        }
                    }
                }
                if light.supportsColor && !isCharger {
                    section("Couleur") {
                        HStack(spacing: 6) {
                            ForEach(HueColor.presets) { preset in
                                ColorSwatch(hex: preset.hex, isActive: light.isOn && light.mirek == nil && HueColor.isClose(light.colorHex, preset.hex)) {
                                    send(LightPatch(on: true, colorHex: preset.hex))
                                }
                                .accessibilityLabel(preset.name)
                            }
                        }
                    }
                }
                if light.supportsTemperature && !isCharger {
                    let mirek = light.mirek ?? 370
                    section("Blanc", trailing: light.mirek.map { "\(FrenchNumber.grouped(HueColor.kelvin(mirek: $0))) K" } ?? "") {
                        ThrottledSlider(value: mirek, range: HueLimits.mirekMin...HueLimits.mirekMax, reversed: true,
                                        accessibilityLabel: "Température de blanc de \(light.name)") { value in
                            send(LightPatch(on: true, mirek: value))
                        }
                    }
                }
                if !light.effects.isEmpty && !isCharger {
                    section("Effets") {
                        effects(light)
                    }
                }
                if let error = hue.lastError {
                    Text(error)
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.warning)
                }
            } else {
                Text("Cette lampe n'est plus connue du pont.")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
        .padding(theme.space.cardPadding)
        .frame(width: 400, alignment: .leading)
        .background(theme.colors.elevated)
    }

    /// Rond et interrupteur de la couleur réelle de la lampe (couleur de données), comme les pièces de l'accueil :
    /// pas de vert d'état pour un simple allumage.
    private func header(_ light: Light) -> some View {
        let hex = light.colorHex ?? LampTileState.warmWhiteHex
        let isLit = light.isOn && light.isReachable
        return HStack(spacing: 12) {
            IconCircle(systemImage: light.symbolName,
                       fill: isLit ? (Color(hexString: hex) ?? theme.colors.primary) : theme.materials.control,
                       foreground: isLit ? theme.ink(for: hex) : theme.colors.textTertiary, diameter: 44, glows: isLit)
            VStack(alignment: .leading, spacing: 2) {
                Text(light.name)
                    .font(TotemFont.sectionTitle)
                    .foregroundStyle(theme.colors.text)
                if let room = light.roomName {
                    Text(room)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer(minLength: 8)
            PowerSwitch(isOn: light.isOn, tintHex: hex, label: light.name, value: light.statusText) { on in
                send(LightPatch(on: on))
            }
            .disabled(!light.isReachable || light.id == services.hue.chargerPlugId)
        }
    }

    private func effects(_ light: Light) -> some View {
        let columns = [GridItem(.adaptive(minimum: 150), spacing: 8)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(light.effects, id: \.self) { effect in
                let active = light.activeEffect == effect
                Button {
                    let hue = services.hue
                    hue.perform("Effet \(effect.rawValue)") { try await hue.playEffect(effect, on: light.id) }
                } label: {
                    Text(effect.label).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceButtonStyle(fill: active ? theme.colors.surface3 : theme.colors.surface2, minHeight: 60))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            if light.activeEffect != nil {
                Button {
                    let hue = services.hue
                    hue.perform("Arrêt de l'effet") { try await hue.stopEffect(on: light.id) }
                } label: {
                    Text("Arrêter").frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
            }
        }
    }

    private func section<Content: View>(_ title: String, trailing: String = "", @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardLabel(title)
                Spacer()
                Text(trailing)
                    .font(TotemFont.captionBold)
                    .monospacedDigit()
                    .foregroundStyle(theme.colors.textMuted)
            }
            content()
        }
    }

    private func send(_ patch: LightPatch) {
        let hue = services.hue
        let id = lightId
        hue.perform("Lampe") { try await hue.setLight(id, patch) }
    }
}

enum FrenchNumber {
    /// 2700 donne « 2 700 » (espace insécable fine), comme l'écrit le français.
    static func grouped(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "fr_FR")))
    }

    static func meters(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))) m"
    }
}
