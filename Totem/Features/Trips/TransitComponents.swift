import SwiftUI

/// Rafraîchit Tisséo tant que la vue est affichée pour de vrai : page courante, app au premier
/// plan, sans Bonne nuit, écran noir d'absence ni autre écran par-dessus.
struct TransitRefreshModifier: ViewModifier {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    let page: Page
    var minimumInterval: TimeInterval?

    /// Réveil court : `refresh` décide seul s'il faut appeler (cadence, retrait après échec).
    private static let poll: Duration = .seconds(10)

    func body(content: Content) -> some View {
        let visible = isVisible
        content.task(id: visible) {
            guard visible else { return }
            let clock = services.environment.clock
            while !Task.isCancelled {
                await services.transit.refresh(force: false, minimumInterval: minimumInterval)
                do {
                    try await clock.sleep(for: Self.poll)
                } catch {
                    return
                }
            }
        }
    }

    private var isVisible: Bool {
        let router = services.router
        return TransitPolicy.isVisible(TransitVisibility(
            isAppActive: scenePhase == .active,
            isPageShown: router.page == page,
            hasCoveringScreen: router.screen != nil,
            isBlackout: router.isBlackout,
            isGoodNight: services.modes.isActive(.goodNight)
        ))
    }
}

extension View {
    func refreshesTransit(on page: Page, minimumInterval: TimeInterval? = nil) -> some View {
        modifier(TransitRefreshModifier(page: page, minimumInterval: minimumInterval))
    }
}

/// Pastille de ligne aux couleurs Tisséo.
struct TransitLineBadge: View {
    @Environment(\.theme) private var theme
    let line: TransitLine
    var size: CGFloat = 34

    var body: some View {
        let background = Color(hexString: line.backgroundHex) ?? theme.colors.surface3
        let foreground = Color(hexString: line.foregroundHex) ?? theme.colors.text
        Text(line.shortName)
            .font(.system(size: size * 0.5, weight: .heavy))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 4)
            .frame(minWidth: size, minHeight: size)
            .frame(height: size)
            .background(background, in: .rect(cornerRadius: size * 0.28))
            .accessibilityLabel("Ligne \(line.shortName)")
    }
}

/// Un couple ligne et direction : prochain passage en grand, les suivants à côté.
struct TransitGroupRow: View {
    @Environment(\.theme) private var theme
    let group: TransitGroup
    let now: Date
    let format: FrenchFormat
    var compact = false

    var body: some View {
        let first = group.departures.first
        HStack(alignment: .center, spacing: compact ? 10 : 14) {
            TransitLineBadge(line: group.line, size: compact ? 30 : 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.destinationName.isEmpty ? group.line.name : group.destinationName)
                    .font(compact ? TotemFont.bodyBold : TotemFont.tileName)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !compact, !secondLine.isEmpty {
                    // Deux lignes plutôt qu'une coupée : les minutes ne se réduisent pas.
                    Text(secondLine)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let first {
                VStack(alignment: .trailing, spacing: 0) {
                    if compact {
                        Text(TransitRules.countdown(first.date, now: now, format: format))
                            .font(.system(size: 20, weight: .bold).monospacedDigit())
                            .foregroundStyle(first.date.timeIntervalSince(now) < 60 ? theme.colors.positive : theme.colors.text)
                            .lineLimit(1)
                            // Jamais coupé : c'est la destination qui se réduit dans une colonne étroite.
                            .fixedSize()
                    } else {
                        countdown(first.date)
                    }
                    Text(compact ? compactCaption : format.clock(first.date))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(minHeight: compact ? 40 : 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// Le chiffre en grand, lisible à 2 m, l'unité en petit à côté. « Imminent » reste en blanc : les
    /// perturbations prennent déjà l'orange et le rouge, et l'écran n'a droit qu'à deux couleurs d'état.
    private func countdown(_ date: Date) -> some View {
        let parts = TransitRules.countdownParts(date, now: now, format: format)
        let imminent = date.timeIntervalSince(now) < 60
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(parts.value)
                .font(imminent ? theme.typography.title : theme.typography.value)
                .tracking(imminent ? 0 : theme.typography.valueTracking)
            if let unit = parts.unit {
                Text(unit)
                    .font(theme.typography.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
        .foregroundStyle(theme.colors.text)
        .lineLimit(1)
        .fixedSize()
    }

    /// « puis 7 min, 11 min », suivi de « théorique » ou « en partie théorique » ; le temps réel est l'état normal
    /// et ne s'annonce pas (spécification, principe 5), VoiceOver le dit toujours.
    private var secondLine: String {
        var parts: [String] = []
        let following = followingText
        if !following.isEmpty { parts.append(following) }
        switch group.realTimeKind {
        case .realTime: break
        case .theoretical: parts.append("théorique")
        case .mixed: parts.append("en partie théorique")
        }
        // Coupure possible seulement après une virgule ou un point médian, jamais dans « 9 min ».
        return parts.map { $0.replacingOccurrences(of: " min", with: "\u{00A0}min") }.joined(separator: "\u{00A0}· ")
    }

    /// Carte d'accueil : passages suivants, et « théorique » si aucun n'est en temps réel.
    private var compactCaption: String {
        let following = followingText
        guard group.realTimeKind != .realTime else { return following }
        return following.isEmpty ? "théorique" : "\(following) · théorique"
    }

    private var followingText: String {
        let next = group.departures.dropFirst().map { TransitRules.shortCountdown($0.date, now: now, format: format) }
        return next.isEmpty ? "" : "puis " + next.joined(separator: ", ")
    }

    private var spoken: String {
        let times = group.departures.map { TransitRules.countdown($0.date, now: now, format: format) }.joined(separator: ", ")
        let kind = group.realTimeKind == .realTime ? "temps réel" : "horaire théorique"
        return "Ligne \(group.line.shortName) vers \(group.destinationName) : \(times), \(kind)"
    }
}

/// Une perturbation : importante en rouge, sinon en orange.
struct TransitDisruptionRow: View {
    @Environment(\.theme) private var theme
    let disruption: TransitDisruption
    var showsContent = true

    var body: some View {
        let tint = disruption.importance == .important ? theme.colors.danger : theme.colors.warning
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: disruption.importance == .important ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(disruption.title)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(disruption.importance == .important ? tint : theme.colors.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if showsContent, !disruption.content.isEmpty, disruption.content != disruption.title {
                    Text(disruption.content)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
