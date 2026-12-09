import SwiftUI

/// Carte Soleil de l'accueil (demi-carte) : l'arc du jour, et un seul complément, le parapluie et l'heure de
/// début s'il va pleuvoir, ou l'heure du prochain lever la nuit. Le reste est sur la page Météo.
struct HomeSunCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            let time = services.environment.time
            let snapshot = services.weather.snapshot
            if let snapshot, let today = snapshot.daily.first(where: { time.isSameDay($0.date, context.date) }),
               let sunrise = today.sunrise, let sunset = today.sunset {
                let format = FrenchFormat(time: time)
                Button { services.router.show(.weather) } label: {
                    Card(padding: theme.space.cardPaddingCompact, alignment: .leading) {
                        SunArcLayout(sunrise: sunrise, sunset: sunset, now: context.date, format: format) {
                            complement(snapshot, now: context.date, format: format)
                        }
                    }
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(snapshot, sunrise: sunrise, sunset: sunset, now: context.date, format: format))
                .accessibilityHint("Ouvre la page Météo")
            }
        }
    }

    /// Pluie de la journée ; rien si la pastille de l'en-tête annonce déjà la pluie dans l'heure.
    private func rainStart(_ snapshot: WeatherSnapshot, now: Date) -> Date? {
        guard RainOutlook.evaluate(services.weather.nowcast, now: now) == nil else { return nil }
        return ArrivalDepartureRules.rainNote(now: now, threshold: services.settings.value.automations.rainThresholdPercent,
                                              weather: snapshot, nowcast: services.weather.nowcast,
                                              time: services.environment.time)
    }

    /// Prochain lever, seulement quand le soleil est couché (nuit ou matin d'hiver avant le lever).
    private func nightSunrise(_ snapshot: WeatherSnapshot, now: Date) -> Date? {
        let time = services.environment.time
        let today = snapshot.daily.first { time.isSameDay($0.date, now) }
        guard SunArcRules.progress(now: now, sunrise: today?.sunrise, sunset: today?.sunset) == nil else { return nil }
        return SunArcRules.nextSunrise(now: now, sunrises: snapshot.daily.compactMap(\.sunrise))
    }

    @ViewBuilder
    private func complement(_ snapshot: WeatherSnapshot, now: Date, format: FrenchFormat) -> some View {
        if let start = rainStart(snapshot, now: now) {
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: "umbrella.fill")
                    .font(.system(size: 28, weight: .semibold))
                Text(start > now ? format.clock(start) : "maintenant")
                    .font(start > now ? TotemFont.value : TotemFont.body)
                    .tracking(start > now ? theme.typography.valueTracking : 0)
                    .lineLimit(1)
            }
            .foregroundStyle(theme.colors.text)
        } else if let sunrise = nightSunrise(snapshot, now: now) {
            // Soleil couché : l'arc seul resterait vide ; l'heure du prochain lever se lit de loin.
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: "sunrise.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .symbolRenderingMode(.multicolor)
                Text(format.clock(sunrise))
                    .font(TotemFont.value)
                    .tracking(theme.typography.valueTracking)
                    .lineLimit(1)
            }
            .foregroundStyle(theme.colors.text)
        }
    }

    private func spoken(_ snapshot: WeatherSnapshot, sunrise: Date, sunset: Date, now: Date, format: FrenchFormat) -> String {
        var parts = ["Lever à \(format.spokenClock(sunrise))", "coucher à \(format.spokenClock(sunset))"]
        if let start = rainStart(snapshot, now: now) {
            parts.append(start > now ? "pluie à \(format.spokenClock(start))" : "pluie dès maintenant")
        }
        if let next = nightSunrise(snapshot, now: now), next != sunrise {
            parts.append("prochain lever à \(format.spokenClock(next))")
        }
        return parts.joined(separator: ", ")
    }
}

/// Arc et complément d'une demi-carte : côte à côte quand ils tiennent, sinon (colonne étroite de 284 pt, heure
/// de pluie ou de lever en `valeur`) le complément passe sous un arc aplati, à la même largeur.
struct SunArcLayout<Complement: View>: View {
    static var compactSize: CGSize { CGSize(width: SunArcView.standardSize.width, height: 32) }

    @Environment(\.theme) private var theme
    let sunrise: Date
    let sunset: Date
    let now: Date
    let format: FrenchFormat
    @ViewBuilder var complement: Complement

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // Pas de Spacer : il compterait un second écart dans la largeur idéale que mesure ViewThatFits.
            HStack(alignment: .center, spacing: theme.space.grid) {
                arc(SunArcView.standardSize)
                complement
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: theme.space.iconGap) {
                arc(Self.compactSize)
                complement
            }
        }
    }

    private func arc(_ size: CGSize) -> some View {
        SunArcView(sunrise: sunrise, sunset: sunset, now: now, format: format, size: size)
    }
}

/// Arc du soleil : demi-ellipse du lever au coucher, partie parcourue en blanc, soleil à sa place.
/// La nuit, l'arc est en pointillé et sans soleil. Redessiné une fois par minute, sans animation.
struct SunArcView: View {
    static let standardSize = CGSize(width: 200, height: 56)
    static var sunDiameter: CGFloat { SunArcShape.sunDiameter }

    @Environment(\.theme) private var theme
    let sunrise: Date
    let sunset: Date
    let now: Date
    let format: FrenchFormat
    var emphasizesSunset = false
    var size = SunArcView.standardSize

    var body: some View {
        let progress = SunArcRules.progress(now: now, sunrise: sunrise, sunset: sunset)
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(theme.colors.separator)
                    .frame(height: 1)
                    .offset(y: size.height - 1)
                SunArcShape(to: 1)
                    .stroke(Color.white.opacity(0.20),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: progress == nil ? [4, 4] : []))
                if let progress {
                    SunArcShape(to: progress)
                        .stroke(theme.colors.text, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    let point = SunArcShape.point(progress, in: size)
                    Circle()
                        .fill(theme.colors.text)
                        .frame(width: Self.sunDiameter, height: Self.sunDiameter)
                        .shadow(color: .white.opacity(0.5), radius: 6)
                        .offset(x: point.x - Self.sunDiameter / 2, y: point.y - Self.sunDiameter / 2)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            HStack {
                Text(format.clock(sunrise))
                    .foregroundStyle(theme.colors.textTertiary)
                Spacer(minLength: 8)
                Text(format.clock(sunset))
                    .foregroundStyle(emphasizesSunset ? theme.colors.text : theme.colors.textTertiary)
            }
            .font(TotemFont.caption.monospacedDigit())
            .frame(width: size.width)
        }
        .accessibilityHidden(true)
    }
}

/// Demi-ellipse posée sur l'horizon, du lever jusqu'à la fraction `to`. Marge de la moitié du soleil sur les bords.
struct SunArcShape: Shape {
    static let sunDiameter: CGFloat = 12
    var to: Double

    static func point(_ progress: Double, in size: CGSize) -> CGPoint {
        let inset = sunDiameter / 2
        let unit = SunArcRules.point(progress: progress)
        return CGPoint(x: inset + unit.x * (size.width - 2 * inset),
                       y: size.height - unit.y * (size.height - inset))
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = max(1, Int((48 * min(1, max(0, to))).rounded(.up)))
        for step in 0...steps {
            let point = Self.point(to * Double(step) / Double(steps), in: rect.size)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
