import SwiftUI

/// Affichage de la page Plan : les pièces (vue principale) ou le plan dessiné.
enum PlanPageView: String, CaseIterable, Sendable {
    case rooms, plan

    var title: String {
        switch self {
        case .rooms: "Pièces"
        case .plan: "Plan"
        }
    }

    var symbol: String {
        switch self {
        case .rooms: "square.grid.2x2"
        case .plan: "map"
        }
    }
}

/// Sélecteur à deux segments, en aplat : jamais de verre dans l'en-tête de page.
struct PlanViewPicker: View {
    @Environment(\.theme) private var theme
    @Binding var selection: PlanPageView

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlanPageView.allCases, id: \.self) { view in
                let isSelected = selection == view
                Button { selection = view } label: {
                    Label(view.title, systemImage: view.symbol)
                        .font(TotemFont.bodyStrong)
                        .foregroundStyle(isSelected ? theme.colors.text : theme.colors.textMuted)
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .frame(maxHeight: .infinity)
                        .background {
                            if isSelected { Capsule().fill(theme.materials.controlPressed) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(height: theme.space.minTouch)
        .background(theme.materials.control, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Affichage")
    }
}

/// Grand curseur vertical de luminosité, à la manière du centre de contrôle : le remplissage monte du bas, de la
/// couleur réelle de la pièce. Le glissement est relatif (un toucher seul ne change rien) et passe par le même
/// throttle que les curseurs de l'accueil (`ThrottledSender`, 250 ms, la dernière valeur au relâcher).
struct RoomBrightnessSlider: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    /// 0 : pièce éteinte ; 1 à 100 sinon (`PlanRules.sliderLevel`).
    let level: Int
    let tintHex: String
    let roomName: String
    /// Vrai tant que le doigt est sur le curseur.
    var isDragging: Binding<Bool>?
    let send: @MainActor (Int) -> Void

    @State private var draft: Int?
    @State private var start: Int?
    /// Vrai dès que le geste a envoyé une valeur.
    @State private var engaged = false
    /// Remis à faux par SwiftUI quand le geste finit, même annulé (page tournée) : le curseur ne reste pas figé.
    @GestureState private var isTouching = false
    @State private var sender = ThrottledSender()

    static let iconInset: CGFloat = 22
    static let iconSize: CGFloat = 26

    var body: some View {
        let shown = draft ?? level
        let tint = Color(hexString: tintHex) ?? theme.colors.primary
        let shape = RoundedRectangle(cornerRadius: theme.shape.cardRadius - 4, style: .continuous)
        GeometryReader { proxy in
            let height = proxy.size.height
            let filled = height * CGFloat(shown) / 100
            // Le picto passe à l'encre de la couleur quand le remplissage le couvre.
            let coversIcon = filled >= Self.iconInset + Self.iconSize
            ZStack(alignment: .bottom) {
                Rectangle().fill(theme.colors.track)
                Rectangle().fill(tint).frame(height: filled)
                Image(systemName: shown == 0 ? "sun.min" : "sun.max.fill")
                    .font(.system(size: Self.iconSize, weight: .semibold))
                    .foregroundStyle(coversIcon ? theme.ink(for: tintHex) : theme.colors.textMuted)
                    .padding(.bottom, Self.iconInset)
            }
            .clipShape(shape)
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 2)
                    .updating($isTouching) { _, touching, _ in touching = true }
                    .onChanged { value in
                        let origin = start ?? level
                        start = origin
                        guard let next = PlanRules.draggedLevel(start: origin, translation: value.translation,
                                                                height: height, engaged: engaged) else { return }
                        if !engaged {
                            engaged = true
                            isDragging?.wrappedValue = true
                        }
                        draft = next
                        sender.call(next, clock: services.environment.clock, send: send)
                    }
                    .onEnded { value in
                        if engaged, let origin = start,
                           let next = PlanRules.draggedLevel(start: origin, translation: value.translation,
                                                             height: height, engaged: true) {
                            sender.call(next, clock: services.environment.clock, send: send)
                        }
                        finish()
                    }
            )
        }
        .onChange(of: isTouching) { _, touching in
            if !touching { finish() }
        }
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel("Luminosité de \(roomName)")
        .accessibilityValue(shown == 0 ? "Éteinte" : "\(shown) %")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: send(min(100, max(1, level) + 10))
            // Éteinte, rien à baisser : on n'allume pas une pièce en voulant l'assombrir.
            case .decrement: if level > 1 { send(max(1, level - 10)) }
            @unknown default: break
            }
        }
    }

    /// Fin du geste, normale ou annulée : la dernière valeur part, le curseur reprend celle du service.
    private func finish() {
        guard start != nil else { return }
        if engaged { sender.flush() }
        draft = nil
        start = nil
        engaged = false
        isDragging?.wrappedValue = false
    }
}

/// Bouton de scène d'une pièce : aplat de contrôle, blanc plein quand la scène est en cours (comme les modes de
/// l'accueil). Sa hauteur suit la place que lui laisse la carte.
struct PlanSceneButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let isActive: Bool
    var minHeight: CGFloat = 56
    var padding: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
        let pressed = configuration.isPressed
        let fill: Color = isActive ? PrimaryButtonStyle.fill(theme: theme, isPressed: pressed, isEnabled: isEnabled)
            : (pressed ? theme.materials.controlPressed : theme.materials.control)
        configuration.label
            .font(TotemFont.bodyStrong)
            .foregroundStyle(isActive ? theme.colors.primaryText : theme.colors.text)
            .padding(.horizontal, padding)
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .leading)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(isActive ? 0 : 0.10), lineWidth: 1))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Scènes lancées depuis la page Plan, et leur marque (`HomeModeMark`), une par pièce. Même déroulé que les modes
/// de l'accueil : marque tout de suite, attend que la file des commandes Hue ait passé la scène, efface la marque si
/// elle échoue, sinon relève l'état des lampes une fois la scène installée. Les marques sont propres à la page : une
/// scène lancée de l'accueil n'est pas marquée ici, et inversement (décision 031).
@MainActor
@Observable
final class PlanSceneLauncher {
    private(set) var marks: [String: HomeModeMark] = [:]
    @ObservationIgnored private var launches: [String: Int] = [:]

    func isActive(_ scene: HueScene, lights: [Light], chargerId: Light.ID?) -> Bool {
        HomeModeRules.isActive(marks[Self.key(scene.roomId)], sceneId: scene.id, lights: lights, chargerId: chargerId)
    }

    func activate(_ scene: HueScene, hue: any HueService, clock: any AppClock) {
        let key = Self.key(scene.roomId)
        let launch = (launches[key] ?? 0) + 1
        launches[key] = launch
        marks[key] = HomeModeMark(sceneId: scene.id, roomId: scene.roomId, states: nil)
        let outcome = PlanSceneOutcome()
        let task = hue.perform("Scène \(scene.name)") {
            do {
                try await hue.activateScene(scene.id)
            } catch {
                outcome.failed = !(error is CancellationError)
                throw error
            }
        }
        Task {
            await task.value
            guard launches[key] == launch else { return }
            if outcome.failed {
                marks[key] = nil
                return
            }
            try? await clock.sleep(for: HomeModeRules.settleDelay)
            guard launches[key] == launch, let current = marks[key], current.states == nil else { return }
            let settled = HomeModeRules.settled(current, lights: hue.lights, chargerId: hue.chargerPlugId)
            // Scène remplacée dans la file par un geste plus récent qui a tout éteint : pas de scène à marquer.
            marks[key] = settled.states?.values.contains(where: \.isOn) == true ? settled : nil
        }
    }

    private static func key(_ roomId: Room.ID?) -> String {
        roomId ?? ""
    }
}

@MainActor
private final class PlanSceneOutcome {
    var failed = false
}
