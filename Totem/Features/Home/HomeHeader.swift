import AVKit
import SwiftUI

/// Ouvre le QR code du Wi-Fi invités (fenêtre surgissante du `PagerView`), par le même chemin que le dock.
/// Toujours égale à elle-même : l'action ne change pas d'une mise à jour à l'autre, rien à invalider.
struct GuestWifiAction: Equatable {
    var open: @MainActor @Sendable () -> Void = {}

    @MainActor func callAsFunction() { open() }

    static func == (lhs: GuestWifiAction, rhs: GuestWifiAction) -> Bool { true }
}

extension EnvironmentValues {
    @Entry var showGuestWifi = GuestWifiAction()
}

/// En-tête de l'accueil (décision 029), deux lignes :
/// - la date, et à droite les actions rapides (Réveil, AirPlay, QR Wi-Fi), pastilles de 44 pt ;
/// - l'horloge, lisible à 3 m, et à droite au plus quatre pastilles d'information (`HomeHeaderRules`).
/// Les actions sont à part des informations : elles font quelque chose, les autres disent quelque chose.
struct HomeHeader: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    var foldedCount = 0
    var openFolded: () -> Void = {}
    @State private var wake: WakeAlarmsSnapshot?

    static let actionsHeight: CGFloat = 60
    static let pillsHeight: CGFloat = 64
    static let height: CGFloat = actionsHeight + 4 + pillsHeight

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let time = services.environment.time
            let format = FrenchFormat(time: time)
            VStack(spacing: 4) {
                HStack(alignment: .center, spacing: theme.space.grid) {
                    Text(format.longDate(timeline.date))
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    Spacer(minLength: theme.space.gutter)
                    HomeQuickActions(wake: wake)
                }
                .frame(height: Self.actionsHeight)
                HStack(alignment: .bottom, spacing: theme.space.gutter) {
                    Text(format.clock(timeline.date))
                        .font(TotemFont.display)
                        .tracking(theme.typography.displayTracking)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityLabel("Il est \(format.clock(timeline.date))")
                    Spacer(minLength: 8)
                    HomeHeaderPills(context: context(now: timeline.date, time: time), foldedCount: foldedCount) {
                        HomeFoldedPill(count: $0, open: openFolded)
                    }
                }
                .frame(height: Self.pillsHeight, alignment: .bottom)
            }
            .task(id: WakeKey(day: WakeAlarmRules.targetDay(now: timeline.date, time: time),
                              isScreenOpen: services.router.screen == .wakeAlarms,
                              alarms: services.settings.value.wakeAlarms.alarms)) {
                wake = await services.wakeAlarms.load()
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func context(now: Date, time: TimeContext) -> HomeContextPill? {
        let period = services.ambiance.displayedMoment(at: now)?.period
        return HomeHeaderRules.context(
            now: now,
            bins: BinRules.reminder(services.settings.value.bins, now: now, time: time),
            events: services.calendar.authorization == .fullAccess ? services.calendar.events : [],
            isEvening: HomeHeaderRules.isEvening(period: period, now: now, time: time),
            wake: wake?.choice.enabledSorted.first,
            morningIsOff: wake?.defaultChoice.reason != nil,
            wakeShownElsewhere: true,
            time: time
        )
    }
}

private struct WakeKey: Hashable {
    var day: Date
    var isScreenOpen: Bool
    var alarms: [WallClock]
}

/// Pastille « 3 de plus » : les cartes que le gabarit a dû replier. Rien si aucune.
struct HomeFoldedPill: View {
    @Environment(\.theme) private var theme
    let count: Int
    let open: () -> Void

    var body: some View {
        if count > 0 {
            let shape = RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
            Button(action: open) {
                InfoPill(value: HomeHeaderRules.foldedText(count), systemImage: "rectangle.stack.fill",
                         symbolTint: theme.colors.textMuted, compactValue: true)
            }
            .buttonStyle(GlassPressStyle(shape: shape))
            .accessibilityLabel(count == 1 ? "Une carte de plus" : "\(count) cartes de plus")
            .accessibilityHint("Ouvre les cartes qui ne tiennent pas sur l'accueil")
        }
    }
}

// MARK: Actions rapides

/// Réveil, AirPlay et QR Wi-Fi : trois pastilles de 44 pt dans une zone de toucher de 60 pt.
private struct HomeQuickActions: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.showGuestWifi) private var showGuestWifi
    let wake: WakeAlarmsSnapshot?

    var body: some View {
        HStack(spacing: theme.space.iconGap) {
            Button { services.router.present(.wakeAlarms) } label: {
                QuickActionLabel(systemImage: "alarm.fill", text: wakeText)
            }
            .buttonStyle(QuickActionStyle())
            .accessibilityLabel(wakeSpoken)
            .accessibilityHint("Ouvre les réveils de demain")

            AirPlayQuickAction()

            Button { showGuestWifi() } label: {
                QuickActionLabel(systemImage: "qrcode", text: "Wi-Fi")
            }
            .buttonStyle(QuickActionStyle())
            .accessibilityLabel("QR code du Wi-Fi invités")
        }
    }

    private var times: [WallClock] { wake?.choice.enabledSorted ?? [] }

    private var wakeText: String {
        guard wake != nil else { return "Réveil" }
        guard let first = times.first else { return "Aucun réveil" }
        let more = times.count > 1 ? " +\(times.count - 1)" : ""
        return WakeAlarmRules.timeText(first) + more
    }

    private var wakeSpoken: String {
        guard wake != nil else { return "Réveils de demain" }
        guard !times.isEmpty else { return "Aucun réveil demain" }
        return "Réveil demain à " + times.map(WakeAlarmRules.timeText).joined(separator: ", ")
    }
}

private struct QuickActionLabel: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let text: String

    var body: some View {
        HStack(spacing: theme.space.iconGap) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
            Text(text)
                .font(TotemFont.bodyStrong.monospacedDigit())
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
        }
        .padding(.horizontal, theme.space.cardPaddingCompact)
        .frame(height: 44)
        .fixedSize()
    }
}

/// Pastille de 44 pt en verre ; la zone de toucher déborde à 60 pt.
private struct QuickActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuickActionBody(configuration: configuration)
    }

    private struct QuickActionBody: View {
        @Environment(\.theme) private var theme
        let configuration: Configuration

        var body: some View {
            configuration.label
                .glass(Capsule(), isPressed: configuration.isPressed)
                .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
                .contentShape(Rectangle())
        }
    }
}

/// AirPlay : la pastille ouvre directement le sélecteur de sortie d'iOS. `AVRoutePickerView` n'a pas d'API pour
/// s'ouvrir par le code : sa vue, transparente, couvre toute la pastille et reçoit le toucher elle-même.
private struct AirPlayQuickAction: View {
    @Environment(\.theme) private var theme

    var body: some View {
        QuickActionLabel(systemImage: "airplayaudio", text: "AirPlay")
            .glass(Capsule())
            .overlay { InvisibleRoutePicker() }
            .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("AirPlay, choisir la sortie audio")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { InvisibleRoutePicker.open() }
    }
}

private struct InvisibleRoutePicker: UIViewRepresentable {
    @MainActor private static weak var current: AVRoutePickerView?

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        view.backgroundColor = .clear
        view.tintColor = .clear
        view.activeTintColor = .clear
        view.isAccessibilityElement = false
        Self.current = view
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}

    /// Pour VoiceOver : déclenche le bouton interne du sélecteur.
    @MainActor static func open() {
        guard let view = current else { return }
        let button = view.subviews.compactMap { $0 as? UIButton }.first
        button?.sendActions(for: .touchUpInside)
    }
}
