import SwiftUI

/// Écran de la cheminée : un feu dessiné, les lampes de la pièce en flammes, l'éclairage d'avant rendu en sortant.
struct FireplaceView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let session = services.fireplace
        ZStack {
            Color.black.ignoresSafeArea()
            // Quand la télé montre déjà le feu, l'iPad le fige : deux Canvas à 15 i/s pèsent sur l'A10.
            FireAnimation(isPaused: reduceMotion || services.externalDisplay.isShowingFireplace)
                .ignoresSafeArea()
            FullScreenScaffold {
                FireplaceHeader(phase: session.phase, closesToSettings: services.ambiance.fireplaceOpenedFromSettings) {
                    close()
                }
            } content: {
                EmptyView()
            }
        }
        // Le feu se regarde le soir, quel que soit le style choisi.
        .environment(\.theme, .base)
        .preferredColorScheme(.dark)
        // Ouverte pendant que le pont se reconnecte (retour au premier plan) : le feu prend les lampes dès qu'il
        // répond. `begin()` ne fait rien si la cheminée brûle déjà.
        .task(id: services.hue.connection == .connected) { await session.begin() }
        .onDisappear {
            services.ambiance.fireplaceOpenedFromSettings = false
            let router = services.router
            let exit = FireplaceRules.exit(nextScreen: router.screen, isBlackout: router.isBlackout,
                                           isGoodNight: services.modes.isActive(.goodNight))
            Task { await session.end(exit) }
        }
    }

    /// Ouverte depuis les Réglages, la cheminée y ramène (même priorité : l'écran est remplacé).
    private func close() {
        if services.ambiance.fireplaceOpenedFromSettings {
            services.router.presentSettings(.ambiance)
        } else {
            services.router.dismiss(.fireplace)
        }
    }
}

/// En-tête des écrans plein écran (décision 023) : retour qui éteint le feu, titre, heure ; l'état des lampes dessous.
/// Le retour est en aplat : un verre posé sur le feu animé recalculerait son flou à chaque image.
private struct FireplaceHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let phase: FireplaceSession.Phase
    let closesToSettings: Bool
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.grid) {
            FullScreenHeader(title: "Cheminée") {
                BackPill(title: closesToSettings ? "Réglages" : BackPill.back,
                         accessibilityLabel: closesToSettings ? "Éteindre le feu et revenir aux Réglages"
                                                              : "Éteindre le feu et fermer la cheminée",
                         action: close)
            } trailing: {
                TimelineView(.everyMinute) { context in
                    Text(FrenchFormat(time: services.environment.time).clock(context.date))
                        .font(TotemFont.title.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Text(status)
                .font(TotemFont.body)
                .foregroundStyle(isWarning ? theme.colors.warning : theme.colors.textMuted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .environment(\.flattensGlass, true)
    }

    private var status: String {
        switch phase {
        case .idle, .starting: "Allumage des lampes"
        case .burning(let summary): summary
        case .unavailable(let message): message
        }
    }

    private var isWarning: Bool {
        if case .unavailable = phase { return true }
        return false
    }
}

/// Feu dessiné à 15 images par seconde : quelques langues de flamme en dégradé, des braises qui montent,
/// deux bûches. Ni flou ni vidéo, pour rester léger sur l'A10.
struct FireAnimation: View {
    static let frameInterval = 1.0 / 15
    var isPaused = false
    /// Largeur maximale du foyer ; la télé la lève pour un feu à la même échelle que sur l'iPad.
    var maxWidth: CGFloat = FirePainter.defaultMaxWidth

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: isPaused)) { context in
            Canvas { context2D, size in
                FirePainter(size: size, time: context.date.timeIntervalSinceReferenceDate, maxWidth: maxWidth).draw(in: &context2D)
            }
        }
        .accessibilityHidden(true)
    }
}

struct FirePainter {
    static let defaultMaxWidth: CGFloat = 460

    let size: CGSize
    let time: Double
    var maxWidth: CGFloat = FirePainter.defaultMaxWidth

    private var centerX: CGFloat { size.width / 2 }
    private var baseY: CGFloat { size.height * 0.8 }
    private var width: CGFloat { min(size.width * 0.42, maxWidth) }
    private var height: CGFloat { size.height * 0.52 }

    private static let ember = Color(red: 0.55, green: 0.08, blue: 0.02)
    private static let red = Color(red: 0.86, green: 0.22, blue: 0.04)
    private static let orange = Color(red: 1, green: 0.52, blue: 0.1)
    private static let yellow = Color(red: 1, green: 0.84, blue: 0.42)
    private static let core = Color(red: 1, green: 0.96, blue: 0.82)
    private static let wood = Color(red: 0.2, green: 0.11, blue: 0.06)
    private static let woodEdge = Color(red: 0.42, green: 0.2, blue: 0.08)

    func draw(in context: inout GraphicsContext) {
        drawGlow(in: &context)
        context.blendMode = .plusLighter
        drawFlames(in: &context, count: 7, spread: 1, tall: 1, colors: [Self.ember, Self.red, Self.red.opacity(0)], seed: 0)
        drawFlames(in: &context, count: 5, spread: 0.72, tall: 0.78, colors: [Self.red, Self.orange, Self.orange.opacity(0)], seed: 11)
        drawFlames(in: &context, count: 4, spread: 0.45, tall: 0.5, colors: [Self.yellow, Self.yellow, Self.yellow.opacity(0)], seed: 23)
        drawFlames(in: &context, count: 2, spread: 0.22, tall: 0.26, colors: [Self.core, Self.core.opacity(0.6), Self.core.opacity(0)], seed: 37)
        drawEmbers(in: &context)
        context.blendMode = .normal
        drawLogs(in: &context)
    }

    /// Bruit lisse dans [0, 1] : somme de sinus aux fréquences non multiples, sans tirage aléatoire.
    private func noise(_ x: Double) -> Double {
        0.5 + 0.25 * sin(x) + 0.15 * sin(2.7 * x + 1.3) + 0.1 * sin(5.3 * x + 0.7)
    }

    private func drawGlow(in context: inout GraphicsContext) {
        let flicker = 0.75 + 0.25 * noise(time * 3.1)
        let radius = width * 1.3
        // Tout l'écran est rempli : le dégradé s'éteint seul, sans bord d'ellipse visible.
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [Self.orange.opacity(0.3 * flicker), Self.red.opacity(0.1 * flicker), .clear]),
            center: CGPoint(x: centerX, y: baseY - radius * 0.2), startRadius: 0, endRadius: radius))
    }

    private func drawFlames(in context: inout GraphicsContext, count: Int, spread: CGFloat, tall: CGFloat,
                            colors: [Color], seed: Double) {
        let span = width * spread
        let step = span / CGFloat(count)
        let middle = Double(count - 1) / 2
        for index in 0..<count {
            let k = seed + Double(index) * 1.37
            let distance = middle > 0 ? abs(Double(index) - middle) / (middle + 0.5) : 0
            let profile = 1 - 0.55 * distance * distance
            let x = centerX - span / 2 + step * (CGFloat(index) + 0.5)
            let half = step * CGFloat(0.6 + 0.4 * profile)
            let h = height * tall * CGFloat(profile * (0.6 + 0.4 * noise(time * 2.2 + k * 2.1)))
            let sway = sin(time * 2.3 + k * 3) * 0.55 + sin(time * 5.1 + k) * 0.2
            let tip = CGPoint(x: x + half * CGFloat(sway), y: baseY - h)
            var path = Path()
            path.move(to: CGPoint(x: x - half, y: baseY))
            path.addCurve(to: tip, control1: CGPoint(x: x - half, y: baseY - h * 0.45),
                          control2: CGPoint(x: tip.x - half * 0.35, y: baseY - h * 0.72))
            path.addCurve(to: CGPoint(x: x + half, y: baseY), control1: CGPoint(x: tip.x + half * 0.35, y: baseY - h * 0.72),
                          control2: CGPoint(x: x + half, y: baseY - h * 0.45))
            path.closeSubpath()
            context.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: x, y: baseY),
                                                     endPoint: CGPoint(x: x, y: baseY - h)))
        }
    }

    private func drawEmbers(in context: inout GraphicsContext) {
        for index in 0..<14 {
            let k = Double(index)
            let period = 2.4 + Double(index % 5) * 0.55
            let phase = (time / period + k * 0.137).truncatingRemainder(dividingBy: 1)
            let drift = (k * 0.618).truncatingRemainder(dividingBy: 1) - 0.5
            let x = centerX + CGFloat(drift) * width * 0.8 + CGFloat(sin(time * 1.3 + k) * 14)
            let y = baseY - CGFloat(phase) * height * 1.15
            let radius = 1.5 + CGFloat(index % 3)
            let alpha = (1 - phase) * 0.85
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(Self.yellow.opacity(alpha)))
        }
    }

    private func drawLogs(in context: inout GraphicsContext) {
        let logWidth = width * 1.05
        let logHeight = max(18, width * 0.11)
        for (angle, offset) in [(-0.09, -0.12), (0.1, 0.12)] {
            var layer = context
            layer.translateBy(x: centerX + width * CGFloat(offset), y: baseY + logHeight * 0.35)
            layer.rotate(by: .radians(angle))
            let rect = CGRect(x: -logWidth / 2, y: -logHeight / 2, width: logWidth, height: logHeight)
            let shape = Path(roundedRect: rect, cornerRadius: logHeight / 2)
            layer.fill(shape, with: .linearGradient(Gradient(colors: [Self.woodEdge, Self.wood]),
                                                    startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        }
        // Braise sous les bûches, qui pulse avec le feu.
        let pulse = 0.55 + 0.45 * noise(time * 2.6 + 4)
        let bed = CGRect(x: centerX - width * 0.45, y: baseY + logHeight * 0.55, width: width * 0.9, height: logHeight * 0.6)
        context.fill(Path(ellipseIn: bed), with: .radialGradient(
            Gradient(colors: [Self.orange.opacity(0.7 * pulse), Self.red.opacity(0.3 * pulse), .clear]),
            center: CGPoint(x: bed.midX, y: bed.midY), startRadius: 0, endRadius: bed.width / 2))
    }
}
