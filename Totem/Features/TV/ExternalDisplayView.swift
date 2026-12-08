import SwiftUI

/// Vue de la télé : une seule vue légère, non interactive, qui suit l'état de la maison.
/// Pas de carte ni de vidéo ; le feu est le même dessin que sur l'iPad, à 15 images par seconde.
struct ExternalDisplayView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            // Tout est dessiné pour 1920 x 1080 points puis ramené à l'écran relié (720p, 1080p, 4K).
            let unit = max(0.4, min(proxy.size.width / 1920, proxy.size.height / 1080))
            TimelineView(.everyMinute) { context in
                let content = services.tvContent(at: context.date)
                ZStack {
                    Color.black
                    switch content {
                    case .disabled, .black:
                        EmptyView()
                    case .fireplace:
                        FireAnimation(isPaused: reduceMotion, maxWidth: .infinity)
                    case .cooking(let step):
                        TVCookingView(step: step, unit: unit)
                    case .liveMatch(let games):
                        TVMatchView(games: games, now: context.date, unit: unit)
                    case .ambient(let isGuest):
                        TVAmbientView(now: context.date, isGuest: isGuest, unit: unit)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: Kind(content))
                .onChange(of: content == .fireplace, initial: true) { _, isFire in
                    services.externalDisplay.isShowingFireplace = isFire
                }
            }
        }
        .ignoresSafeArea()
        .environment(\.theme, services.theme)
        .preferredColorScheme(services.theme.colorScheme)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nature du contenu, sans ses valeurs : un score qui change ne relance pas le fondu.
    private enum Kind: Equatable {
        case none, fireplace, cooking, match, ambient

        init(_ content: TVContent) {
            switch content {
            case .disabled, .black: self = .none
            case .fireplace: self = .fireplace
            case .cooking: self = .cooking
            case .liveMatch: self = .match
            case .ambient: self = .ambient
            }
        }
    }
}

/// Vue de repos : fond noir, horloge, météo en pictos et lueur du moment de la journée.
/// En mode Invité, « Bienvenue » remplace la date ; rien de personnel n'y figure de toute façon.
private struct TVAmbientView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let now: Date
    let isGuest: Bool
    let unit: CGFloat

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let period = services.ambiance.moment(at: now).period
        ZStack {
            theme.colors.background
            // Lueur statique, jamais animée : la seule couleur vient du moment de la journée.
            RadialGradient(colors: [Self.glow(period).opacity(0.35), .clear], center: .bottomTrailing,
                           startRadius: 0, endRadius: 1300 * unit)
            VStack(alignment: .leading, spacing: 0) {
                Text(isGuest ? "Bienvenue" : format.longDate(now))
                    .font(.system(size: 52 * unit, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                Text(format.clock(now))
                    .font(.system(size: 300 * unit, weight: .bold).monospacedDigit())
                    .tracking(-8 * unit)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 48 * unit) {
                    TVWeather(unit: unit)
                    Spacer(minLength: 0)
                    if period == .evening, let sky = services.weather.snapshot?.sunsetSky, sky.sunset > now {
                        Label(format.clock(sky.sunset), systemImage: "sunset.fill")
                            .font(.system(size: 56 * unit, weight: .semibold).monospacedDigit())
                            .symbolRenderingMode(.multicolor)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
                // Les minuteurs portent des noms de recettes : rien en mode Invité.
                if !isGuest {
                    TVTimersStrip(unit: unit)
                        .padding(.top, 32 * unit)
                }
            }
            .padding(.horizontal, 120 * unit)
            .padding(.vertical, 90 * unit)
        }
    }

    private static func glow(_ period: DayPeriod) -> Color {
        switch period {
        case .morning: Color(red: 0.95, green: 0.62, blue: 0.45)
        case .day: Color(red: 0.4, green: 0.6, blue: 0.85)
        case .evening: Color(red: 0.95, green: 0.4, blue: 0.15)
        case .night: Color(red: 0.2, green: 0.25, blue: 0.5)
        }
    }
}

/// Météo en pictos : icône, température actuelle, maximum et minimum du jour.
private struct TVWeather: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let unit: CGFloat

    var body: some View {
        let weather = services.weather
        let format = FrenchFormat(time: services.environment.time)
        if let current = weather.snapshot?.current {
            HStack(alignment: .center, spacing: 28 * unit) {
                Image(systemName: WeatherCode.symbol(current.weatherCode, isDay: current.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 110 * unit))
                Text(format.temperature(current.temperatureC))
                    .font(.system(size: 120 * unit, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.colors.text)
                if let today = weather.today {
                    VStack(alignment: .leading, spacing: 6 * unit) {
                        Label(format.temperature(today.maxC), systemImage: "arrow.up")
                        Label(format.temperature(today.minC), systemImage: "arrow.down")
                    }
                    .font(.system(size: 44 * unit, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.colors.textMuted)
                }
            }
        }
    }
}

/// Étape en cours du mode cuisine, en très gros, et les minuteurs.
private struct TVCookingView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let step: CookingStep
    let unit: CGFloat

    var body: some View {
        let recipe = services.supabase.recipes.recipes.first { $0.id == step.recipeId }
        VStack(alignment: .leading, spacing: 36 * unit) {
            if let recipe, !recipe.steps.isEmpty {
                let index = min(step.index, recipe.steps.count - 1)
                HStack(alignment: .firstTextBaseline) {
                    Text(recipe.title)
                        .font(.system(size: 48 * unit, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                    Spacer(minLength: 24 * unit)
                    Text("Étape \(index + 1) sur \(recipe.steps.count)")
                        .font(.system(size: 48 * unit, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.colors.accent)
                }
                ProgressCapsule(fraction: Double(index + 1) / Double(recipe.steps.count))
                Text(recipe.steps[index].text)
                    .font(.system(size: 96 * unit, weight: .semibold))
                    .foregroundStyle(theme.colors.text)
                    .minimumScaleFactor(0.35)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Spacer()
            }
            TVTimersStrip(unit: unit)
        }
        .padding(.horizontal, 120 * unit)
        .padding(.vertical, 90 * unit)
        .background(theme.colors.background)
    }
}

/// Score en grand des matchs suivis en cours.
private struct TVMatchView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let games: [RugbyGame]
    let now: Date
    let unit: CGFloat

    var body: some View {
        let format = SportFormat(time: services.environment.time)
        VStack(spacing: 72 * unit) {
            HStack(spacing: 16 * unit) {
                Circle().fill(theme.colors.danger).frame(width: 22 * unit, height: 22 * unit)
                Text("Rugby, en direct")
                    .font(.system(size: 44 * unit, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                Spacer()
                Text(FrenchFormat(time: services.environment.time).clock(now))
                    .font(.system(size: 44 * unit, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.colors.textMuted)
            }
            ForEach(games) { game in
                VStack(spacing: 12 * unit) {
                    HStack(alignment: .center, spacing: 40 * unit) {
                        Text(game.home.shortName)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(format.score(game))
                            .font(.system(size: (games.count > 1 ? 130 : 200) * unit, weight: .bold).monospacedDigit())
                            .fixedSize()
                        Text(game.away.shortName)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: (games.count > 1 ? 64 : 84) * unit, weight: .semibold))
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    Text("\(game.league.displayName) · \(game.status.label)")
                        .font(.system(size: 36 * unit))
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 120 * unit)
        .padding(.vertical, 90 * unit)
        .background(theme.colors.background)
    }
}

/// Minuteurs de cuisine en cours, en lecture seule (la télé ne se touche pas).
private struct TVTimersStrip: View {
    @Environment(\.theme) private var theme
    @Environment(AppServices.self) private var services
    let unit: CGFloat

    var body: some View {
        KitchenTimersTimeline { timers, now in
            if !timers.isEmpty {
                HStack(spacing: 24 * unit) {
                    ForEach(timers.prefix(3)) { timer in
                        let isRinging = services.kitchenTimers.isRinging(timer.id)
                        VStack(alignment: .leading, spacing: 4 * unit) {
                            Text(timer.name)
                                .font(.system(size: 30 * unit, weight: .semibold))
                                .lineLimit(1)
                            Text(isRinging ? "C'est prêt" : KitchenFormat.countdown(timer.remaining(at: now)))
                                .font(.system(size: 56 * unit, weight: .bold).monospacedDigit())
                        }
                        .foregroundStyle(isRinging ? theme.colors.primaryText : theme.colors.text)
                        .padding(.horizontal, 32 * unit)
                        .padding(.vertical, 20 * unit)
                        .frame(maxWidth: 520 * unit, alignment: .leading)
                        .background(isRinging ? theme.colors.warning : theme.colors.surface2.opacity(0.85),
                                    in: .rect(cornerRadius: 24 * unit))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
