import SwiftUI

/// Page Météo (décision 030), à la manière de l'app Météo d'Apple sur iPad, sans défilement vertical : en haut à
/// gauche le temps qu'il fait, à côté la pluie ; dessous les 24 heures qui viennent, en bande qui défile ; puis le
/// vent, l'indice UV et le soleil. À droite, les 10 jours avec leurs barres de plage. Un second onglet montre le
/// radar de pluie et la météo des destinations.
struct WeatherPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var retryNote: String?
    @State private var tab = WeatherTab.initial

    var body: some View {
        TimelineView(.everyMinute) { context in
            let weather = services.weather
            let format = FrenchFormat(time: services.environment.time)
            let settings = services.settings.value.weather
            let place = WeatherPlaceRules.label(placeName: settings.placeName, mode: weather.mode)
            PageScaffold(title: "Météo", mode: weather.mode, subtitle: place) {
                trailing(weather: weather, now: context.date, format: format)
            } content: {
                if tab == .radar {
                    WeatherExtrasView()
                } else if let snapshot = weather.snapshot {
                    ForecastLayout(snapshot: snapshot, nowcast: weather.nowcast, now: context.date, format: format)
                } else {
                    placeholder(status: weather.status)
                }
            }
        }
        .onChange(of: services.router.page) { _, page in
            if page != .weather { tab = .forecast }
        }
    }

    @ViewBuilder
    private func placeholder(status: FetchStatus) -> some View {
        VStack(alignment: .leading, spacing: theme.space.gutter) {
            if case .failed(let message) = status {
                Card {
                    ErrorNote(message: "Météo indisponible. \(message)" + (retryNote.map { " \($0)." } ?? "")) {
                        retry()
                    }
                }
                Spacer()
            } else {
                HStack(alignment: .top, spacing: theme.space.gutter) {
                    VStack(spacing: theme.space.gutter) {
                        Skeleton(height: ForecastLayout.headerHeight)
                        Skeleton(height: ForecastLayout.stripHeight)
                        Skeleton(height: 200)
                    }
                    Skeleton(height: 440)
                        .frame(width: ForecastLayout.dailyWidth)
                }
                Spacer()
            }
            WeatherAttribution()
        }
    }

    /// Rien quand les données sont fraîches ; hors ligne, le picto et l'heure des données.
    @ViewBuilder
    private func trailing(weather: any WeatherService, now: Date, format: FrenchFormat) -> some View {
        WeatherTabSwitch(tab: $tab)
        if let snapshot = weather.snapshot {
            let offline = WeatherFreshness.isOffline(status: weather.status, fetchedAt: snapshot.fetchedAt, now: now)
            if let retryNote {
                Text(retryNote)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            } else if offline {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.colors.textTertiary)
                    Text(format.clock(snapshot.fetchedAt))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WeatherFreshness.spokenText(status: weather.status, fetchedAt: snapshot.fetchedAt,
                                                                now: now, format: format))
            }
            Button {
                retry()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Actualiser la météo")
        }
    }

    private func retry() {
        retryNote = WeatherFreshness.retryText(retryAt: services.weather.retryAt, now: services.environment.clock.now)
        Task {
            await services.weather.refresh(force: true)
            try? await Task.sleep(for: .seconds(4))
            retryNote = nil
        }
    }
}

/// Mention exigée par la licence d'Open-Meteo (CC BY 4.0). Dans la bande du bas, alignée à droite : la poignée
/// du dock occupe le centre de cette bande.
private struct WeatherAttribution: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Link(OpenMeteo.attribution, destination: OpenMeteo.attributionURL)
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textMuted)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .frame(height: DockMetrics.handleClearance)
    }
}

// MARK: Gabarit

/// Gabarit fixe sur 984 x 644 pt (iPad 6, marges de page) : colonne de gauche (maintenant et pluie, heures, trois
/// tuiles), colonne de droite (10 jours). La bande du bas, de la hauteur de la zone de la poignée du dock, ne
/// porte que la mention d'Open-Meteo.
private struct ForecastLayout: View {
    static let headerHeight: CGFloat = 172
    static let stripHeight: CGFloat = 150
    static let dailyWidth: CGFloat = 372
    static let rainWidth: CGFloat = 300

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let snapshot: WeatherSnapshot
    let nowcast: RainNowcast?
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let time = services.environment.time
        let today = snapshot.daily.first { time.isSameDay($0.date, now) }
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: theme.space.gutter) {
                VStack(spacing: theme.space.gutter) {
                    HStack(alignment: .top, spacing: theme.space.gutter) {
                        NowHeader(current: snapshot.current, today: today, format: format)
                        RainCard(glance: RainGlance.evaluate(
                                    nowcast: nowcast, hours: snapshot.hourly, now: now,
                                    threshold: services.settings.value.automations.rainThresholdPercent),
                                 nowcast: nowcast, now: now, format: format)
                            .frame(width: Self.rainWidth)
                    }
                    .frame(height: Self.headerHeight)
                    HourStrip(snapshot: snapshot, now: now, format: format)
                        .frame(height: Self.stripHeight)
                    HStack(spacing: theme.space.gutter) {
                        WindTile(current: snapshot.current)
                        UVTile(snapshot: snapshot, now: now, format: format)
                        SunTile(today: today,
                                tomorrow: snapshot.daily.first { time.daysBetween(now, $0.date) == 1 },
                                sky: snapshot.sunsetSky, now: now, format: format)
                    }
                    .frame(maxHeight: .infinity)
                }
                DailyCard(days: snapshot.daily, current: snapshot.current.temperatureC, now: now, format: format)
                    .frame(width: Self.dailyWidth)
                    .frame(maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
            WeatherAttribution()
        }
    }
}

// MARK: Maintenant

/// Le temps qu'il fait, posé sur le fond comme l'en-tête de l'app Météo : ciel et température en grand, le ciel en
/// mots, puis maximum, minimum et ressenti.
private struct NowHeader: View {
    @Environment(\.theme) private var theme
    let current: CurrentWeather
    let today: DayForecast?
    let format: FrenchFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: theme.space.grid) {
                WeatherSymbol(code: current.weatherCode, isDay: current.isDay, size: 52)
                Text(format.temperature(current.temperatureC))
                    .font(theme.typography.display)
                    .tracking(theme.typography.displayTracking)
                    .foregroundStyle(theme.colors.text)
            }
            Text(WeatherCode.label(current.weatherCode))
                .font(theme.typography.title)
                .foregroundStyle(theme.colors.text)
            HStack(spacing: theme.space.grid) {
                if let today {
                    Label(format.temperature(today.maxC), systemImage: "arrow.up")
                    Label(format.temperature(today.minC), systemImage: "arrow.down")
                }
                Text("Ressenti \(format.temperature(current.apparentC))")
            }
            .labelStyle(CompactLabelStyle())
            .font(TotemFont.body.monospacedDigit())
            .foregroundStyle(theme.colors.textMuted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        // Aligné sur le contenu des cartes du dessous, pas sur leur bord.
        .padding(.leading, theme.space.cardPaddingCompact)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeatherSpeech.current(temperatureC: current.temperatureC, code: current.weatherCode,
                                                  apparentC: current.apparentC, day: today, format: format))
    }
}

/// Flèche fine collée à la valeur, comme « ↑11° » dans l'app Météo.
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.font(.system(size: 13, weight: .bold))
            configuration.title
        }
    }
}

/// En-tête des cartes : picto et nom, en texte secondaire, comme les modules de l'app Météo.
private struct TileHeader: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
            Text(title)
                .font(TotemFont.caption)
        }
        .foregroundStyle(theme.colors.textMuted)
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}

// MARK: Pluie

/// Toujours là : la pluie dans l'heure au quart d'heure près, sinon la prochaine heure où elle est probable
/// (seuil « Parapluie dès » des Réglages), sinon « Pas de pluie ».
private struct RainCard: View {
    @Environment(\.theme) private var theme
    let glance: RainGlance
    let nowcast: RainNowcast?
    let now: Date
    let format: FrenchFormat

    /// Quarts d'heure de l'heure qui vient, quart en cours compris.
    private var slots: [RainSlot] {
        guard let nowcast else { return [] }
        return Array(nowcast.slots.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(5))
    }

    var body: some View {
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: 8) {
                TileHeader(systemImage: "umbrella.fill", title: header)
                switch glance {
                case .soon(let outlook):
                    value(outlook.start(now: now) <= now ? "Maintenant" : format.clock(outlook.start(now: now)))
                    Spacer(minLength: 0)
                    if !slots.isEmpty { bars }
                case .later(let start, let probability):
                    value(glance.isNow(now) ? "Maintenant" : "Vers \(format.spokenClock(start))")
                    Text("Probabilité \(format.percent(Double(probability)))")
                        .font(TotemFont.body.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                    Spacer(minLength: 0)
                case .dry:
                    value("Pas de pluie")
                    Text("d'ici \(WeatherWindow.hourCount) heures")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var header: String {
        switch glance {
        case .soon: "Pluie dans l'heure"
        case .later, .dry: "Pluie"
        }
    }

    private var spoken: String {
        var text = glance.spoken(now: now, format: format, hours: WeatherWindow.hourCount)
        if case .soon = glance, !slots.isEmpty {
            text += ". " + slots.map { WeatherSpeech.rainSlot($0, format: format) }.joined(separator: ", ")
        }
        return text
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(theme.typography.value)
            .tracking(theme.typography.valueTracking)
            .foregroundStyle(theme.colors.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var bars: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(slots, id: \.start) { slot in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(slot.precipitationMm >= RainOutlook.thresholdMm ? theme.colors.text : theme.colors.surface3)
                        .frame(height: barHeight(slot.precipitationMm))
                    Text(format.clock(slot.start))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textTertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 58, alignment: .bottom)
    }

    /// 4 pt pour un quart d'heure sec, jusqu'à 36 pt à 2 mm et au-delà.
    private func barHeight(_ millimeters: Double) -> CGFloat {
        4 + 32 * CGFloat(min(1, max(0, millimeters) / 2))
    }
}

// MARK: Heures

/// Les 24 heures qui viennent, huit à la fois, avec le lever et le coucher du soleil à leur place. La bande défile
/// à l'horizontale sans changer de page (`PagerSwipeLock`), revient sur maintenant une minute après le dernier
/// mouvement et quand on quitte la page. Pendant qu'elle défile, la carte passe en aplat : sur l'A10, des colonnes
/// qui glissent sur un flou le feraient recalculer à chaque image.
private struct HourStrip: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let snapshot: WeatherSnapshot
    let now: Date
    let format: FrenchFormat
    @State private var leading: HourStripItem.ID?
    @State private var motion = PagerMotion()

    /// Colonne de tête et première colonne : la tâche de retour repart à chaque mouvement, et quand l'heure en
    /// cours change, pour revenir sur la première colonne du moment.
    private struct ReturnKey: Equatable {
        let leading: HourStripItem.ID?
        let first: HourStripItem.ID?
    }

    var body: some View {
        let items = HourStripRules.items(hours: snapshot.hourly, days: snapshot.daily, now: now)
        Card(padding: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        column(item, isFirst: index == 0)
                            .containerRelativeFrame(.horizontal, count: HourStripRules.visibleCount, spacing: 0)
                            .accessibilityAction(named: "Heures suivantes") { turn(pages: 1, items: items) }
                            .accessibilityAction(named: "Heures précédentes") { turn(pages: -1, items: items) }
                            .accessibilityAction(named: "Revenir à maintenant") { show(items.first?.id, animated: true) }
                    }
                }
                .scrollTargetLayout()
                .background(PagerSwipeLock())
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .scrollView).minX
                } action: { _ in
                    motion.noteMovement()
                }
            }
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition(id: $leading)
            .scrollIndicators(.hidden)
            // Coupée au bord du contenu de la carte : la neuvième colonne ne paraît pas dans la marge.
            .padding(.horizontal, theme.space.cardPaddingCompact)
            .frame(maxHeight: .infinity)
        }
        .transformEnvironment(\.flattensGlass) { if motion.isMoving { $0 = true } }
        // Le doigt, les actions VoiceOver et le défilement à trois doigts finissent tous sur une colonne : chaque
        // nouvelle colonne de tête relance l'attente, sans écrire un état à chaque image du défilement.
        .task(id: ReturnKey(leading: leading, first: items.first?.id)) {
            guard let first = items.first?.id, leading != nil, leading != first else { return }
            do { try await services.environment.clock.sleep(for: .seconds(HourStripRules.returnDelay)) } catch { return }
            show(first, animated: true)
        }
        .onChange(of: services.router.page) { _, page in
            if page != .weather { show(items.first?.id, animated: false) }
        }
        #if DEBUG
        .task { await WeatherDebugLaunch.scrollHours(items: items) { leading = $0 } }
        #endif
    }

    @ViewBuilder
    private func column(_ item: HourStripItem, isFirst: Bool) -> some View {
        switch item {
        case .hour(let hour):
            let isNow = isFirst && hour.time <= now
            let isDay = hour.isDay ?? WeatherFreshness.isDaylight(at: hour.time, days: snapshot.daily,
                                                                   time: format.time)
            let temperature = isNow ? snapshot.current.temperatureC : hour.temperatureC
            let code = isNow ? snapshot.current.weatherCode : hour.weatherCode
            HourColumn(label: isNow ? "Maint." : "\(format.time.wallClock(of: hour.time).hour) h",
                       isEmphasized: isNow) {
                WeatherSymbol(code: code, isDay: isNow ? snapshot.current.isDay : isDay, size: 28)
            } chance: {
                RainChanceLabel(probability: hour.precipitationProbability, format: format)
            } value: {
                Text(format.temperature(temperature))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isNow
                ? WeatherSpeech.currentHour(temperatureC: temperature, code: code,
                                            probability: hour.precipitationProbability, format: format)
                : WeatherSpeech.hour(hour, now: now, format: format))
        case .sunrise(let date), .sunset(let date):
            let isSunrise = if case .sunrise = item { true } else { false }
            HourColumn(label: format.clock(date), isEmphasized: false) {
                Image(systemName: isSunrise ? "sunrise.fill" : "sunset.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 28))
                    .frame(height: 28 * 1.15)
            } chance: {
                RainChanceLabel(probability: nil, format: format)
            } value: {
                Text(isSunrise ? "Lever" : "Coucher")
                    .font(TotemFont.body)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(isSunrise ? "Lever" : "Coucher") du soleil à \(format.spokenClock(date))")
        }
    }

    private func turn(pages: Int, items: [HourStripItem]) {
        let current = items.firstIndex { $0.id == leading } ?? 0
        let target = HourStripRules.leadingIndex(from: current, pages: pages, count: items.count)
        guard items.indices.contains(target) else { return }
        show(items[target].id, animated: true)
    }

    private func show(_ id: HourStripItem.ID?, animated: Bool) {
        guard leading != id else { return }
        if animated, !reduceMotion {
            withAnimation(.smooth(duration: PageMotion.duration)) { leading = id }
        } else {
            leading = id
        }
    }
}

/// Colonne de la bande : libellé, ciel, probabilité de pluie (place gardée), valeur.
private struct HourColumn<Symbol: View, Chance: View, Value: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    let isEmphasized: Bool
    @ViewBuilder var symbol: Symbol
    @ViewBuilder var chance: Chance
    @ViewBuilder var value: Value

    var body: some View {
        VStack(spacing: 6) {
            Text(label)
                .font(isEmphasized ? theme.typography.bodyStrong : theme.typography.body)
                .foregroundStyle(isEmphasized ? theme.colors.text : theme.colors.textMuted)
                .monospacedDigit()
            symbol
            chance
            value
                .font(theme.typography.title.monospacedDigit())
                .foregroundStyle(theme.colors.text)
                // « Lever » et « Coucher », plus petits que les degrés, gardent la ligne des autres colonnes.
                .frame(height: 28)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Vent

/// Vitesse au centre d'une rose des vents ; la flèche part d'où vient le vent et pointe où il va, comme dans
/// l'app Météo. Rafales dessous, seulement quand elles comptent.
private struct WindTile: View {
    @Environment(\.theme) private var theme
    let current: CurrentWeather

    var body: some View {
        let point = WindRules.origin(speed: current.windKmh, direction: current.windDirection)
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: 8) {
                TileHeader(systemImage: "wind", title: point.map { "Vent \($0.origin)" } ?? "Vent")
                WindDial(speed: current.windKmh, direction: point == nil ? nil : current.windDirection)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let gusts = WindRules.gustText(speed: current.windKmh, gusts: current.gustsKmh) {
                    Text(gusts)
                        .font(TotemFont.body.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WindRules.spoken(speed: current.windKmh, direction: current.windDirection,
                                             gusts: current.gustsKmh))
    }
}

/// Cadran fixe, dessiné une fois par minute au plus : cercle, points cardinaux, flèche.
private struct WindDial: View {
    @Environment(\.theme) private var theme
    let speed: Double
    let direction: Double?

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let radius = side / 2
            ZStack {
                Circle()
                    .strokeBorder(theme.colors.track, lineWidth: 1.5)
                ForEach(Array(["N", "E", "S", "O"].enumerated()), id: \.offset) { index, letter in
                    let angle = Double(index) * .pi / 2
                    Text(letter)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textTertiary)
                        .offset(x: sin(angle) * (radius - 13), y: -cos(angle) * (radius - 13))
                }
                if let direction {
                    WindArrow(gap: radius * 0.4)
                        .stroke(theme.colors.text, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .padding(radius * 0.1)
                        .rotationEffect(.degrees(direction + 180))
                }
                VStack(spacing: -4) {
                    Text("\(Int(jsRound(speed)))")
                        .font(theme.typography.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(theme.colors.text)
                    Text("km/h")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                }
                .monospacedDigit()
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Flèche verticale, pointe en haut, coupée au centre pour laisser la vitesse lisible ; un rond à la queue.
private struct WindArrow: Shape {
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let mid = rect.midX
        let head: CGFloat = 9
        path.move(to: CGPoint(x: mid, y: rect.minY))
        path.addLine(to: CGPoint(x: mid, y: rect.midY - gap))
        path.move(to: CGPoint(x: mid - head, y: rect.minY + head))
        path.addLine(to: CGPoint(x: mid, y: rect.minY))
        path.addLine(to: CGPoint(x: mid + head, y: rect.minY + head))
        path.move(to: CGPoint(x: mid, y: rect.midY + gap))
        path.addLine(to: CGPoint(x: mid, y: rect.maxY - 4))
        path.addEllipse(in: CGRect(x: mid - 4, y: rect.maxY - 8, width: 8, height: 8))
        return path
    }
}

// MARK: UV

/// Indice, niveau en mots, jauge neutre de 0 à 11, et la conduite à tenir.
private struct UVTile: View {
    @Environment(\.theme) private var theme
    let snapshot: WeatherSnapshot
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let index = UVRules.current(snapshot.current, hours: snapshot.hourly, now: now)
        let note = UVRules.note(hours: snapshot.hourly, days: snapshot.daily, now: now, time: format.time)
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: 8) {
                TileHeader(systemImage: "sun.max.fill", title: "Indice UV")
                if let index {
                    Text("\(Int(jsRound(max(0, index))))")
                        .font(theme.typography.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(theme.colors.text)
                        .monospacedDigit()
                    Text(UVLevel.level(index).label)
                        .font(theme.typography.title)
                        .foregroundStyle(theme.colors.text)
                    Gauge(fraction: TemperatureRangeRules.position(index, in: 0...UVRules.scaleTop))
                        .padding(.top, 8)
                    Spacer(minLength: 0)
                } else {
                    Text("--")
                        .font(theme.typography.value)
                        .foregroundStyle(theme.colors.textMuted)
                    Spacer(minLength: 0)
                }
                if let note {
                    Text(UVRules.text(note, now: now, format: format))
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(index.map { UVRules.spoken(index: $0, note: note, now: now, format: format) }
                            ?? "Indice UV inconnu")
    }

    /// Rail neutre et repère blanc : pas de dégradé vert, jaune, rouge, qui prendrait les couleurs d'état.
    private struct Gauge: View {
        @Environment(\.theme) private var theme
        let fraction: Double

        var body: some View {
            GeometryReader { proxy in
                let dot: CGFloat = 10
                Capsule()
                    .fill(theme.colors.track)
                    .frame(height: 6)
                    .overlay(alignment: .leading) {
                        Circle()
                            .fill(theme.colors.text)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1.5))
                            .frame(width: dot, height: dot)
                            .offset(x: (proxy.size.width - dot) * fraction)
                    }
                    .frame(maxHeight: .infinity)
            }
            .frame(height: 10)
        }
    }
}

// MARK: Soleil

/// Prochain événement en grand (lever le matin, coucher l'après-midi, lever de demain le soir), l'arc du jour
/// affiché et l'autre heure dessous. L'étincelle annonce un beau coucher.
private struct SunTile: View {
    @Environment(\.theme) private var theme
    let today: DayForecast?
    let tomorrow: DayForecast?
    let sky: SunsetSky?
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let day = WeatherWindow.displayedSun(now: now, today: today, tomorrow: tomorrow)
        let sparkles = SunsetSparkle.isShown(sky: sky, displayedSunset: day?.sunset)
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: 8) {
                if let sunrise = day?.sunrise, let sunset = day?.sunset {
                    let risesNext = now < sunrise
                    TileHeader(systemImage: risesNext ? "sunrise.fill" : "sunset.fill",
                               title: risesNext ? "Lever" : "Coucher")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(format.clock(risesNext ? sunrise : sunset))
                            .font(theme.typography.value)
                            .tracking(theme.typography.valueTracking)
                            .foregroundStyle(theme.colors.text)
                            .monospacedDigit()
                        if sparkles && !risesNext {
                            Image(systemName: "sparkles")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(theme.colors.text)
                        }
                    }
                    Spacer(minLength: 0)
                    GeometryReader { proxy in
                        SunArcView(sunrise: sunrise, sunset: sunset, now: now, format: format,
                                   emphasizesSunset: sparkles,
                                   size: CGSize(width: proxy.size.width, height: max(30, proxy.size.height - 20)))
                    }
                    .frame(height: 76)
                } else {
                    TileHeader(systemImage: "sun.horizon.fill", title: "Soleil")
                    Text("--")
                        .font(theme.typography.value)
                        .foregroundStyle(theme.colors.textMuted)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(day, sparkles: sparkles))
    }

    private func spoken(_ day: DayForecast?, sparkles: Bool) -> String {
        guard let day, let sunrise = day.sunrise, let sunset = day.sunset else { return "Lever et coucher du soleil inconnus" }
        return WeatherSpeech.sun(sunrise: sunrise, sunset: sunset, sunsetQuality: sparkles ? sky?.quality : nil,
                                 isTomorrow: day.date != today?.date, format: format)
    }
}

// MARK: Jours

/// Dix jours en liste, comme l'app Météo : jour, ciel et probabilité de pluie quand elle compte, minimum, barre de
/// plage sur l'échelle commune des dix jours, maximum. Aujourd'hui porte un repère à la température actuelle.
private struct DailyCard: View {
    @Environment(\.theme) private var theme
    let days: [DayForecast]
    let current: Double
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let bounds = TemperatureRangeRules.bounds(days, current: current) ?? 0...1
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: 4) {
                TileHeader(systemImage: "calendar", title: "\(days.count) jours")
                    .padding(.bottom, 4)
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    if index > 0 {
                        Rectangle().fill(theme.colors.separator).frame(height: 1)
                    }
                    row(day, bounds: bounds)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ day: DayForecast, bounds: ClosedRange<Double>) -> some View {
        let isToday = format.time.isSameDay(day.date, now)
        return HStack(spacing: theme.space.grid) {
            Text(format.relativeDay(day.date, now: now, short: true))
                .font(isToday ? theme.typography.bodyStrong : theme.typography.body)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 96, alignment: .leading)
            VStack(spacing: 2) {
                WeatherSymbol(code: day.weatherCode, size: 24)
                if let chance = RainChance.shown(day.precipitationProbabilityMax) {
                    Text(format.percent(Double(chance)))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(width: 44)
            Text(format.temperature(day.minC))
                .font(theme.typography.body.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 36, alignment: .trailing)
            RangeBar(span: TemperatureRangeRules.span(min: day.minC, max: day.maxC, in: bounds),
                     marker: isToday ? TemperatureRangeRules.position(current, in: bounds) : nil)
            Text(format.temperature(day.maxC))
                .font(theme.typography.body.monospacedDigit())
                .foregroundStyle(theme.colors.text)
                .frame(width: 36, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeatherSpeech.day(day, now: now, format: format))
    }
}

/// Barre de plage neutre, à la manière de l'app Météo mais sans son dégradé de couleurs : il reprendrait le vert
/// et l'orange des états (budget de deux couleurs par écran).
private struct RangeBar: View {
    @Environment(\.theme) private var theme
    let span: (start: Double, end: Double)
    let marker: Double?

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(theme.colors.track)
                Capsule()
                    .fill(LinearGradient(colors: [theme.colors.textMuted, theme.colors.text],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, width * (span.end - span.start)))
                    .offset(x: width * span.start)
                if let marker {
                    Circle()
                        .fill(theme.colors.text)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.7), lineWidth: 1.5))
                        .frame(width: 9, height: 9)
                        .offset(x: (width - 9) * marker)
                }
            }
            .frame(height: 6)
            .frame(maxHeight: .infinity)
        }
        .frame(minWidth: 40)
        .accessibilityHidden(true)
    }
}

/// Goutte et probabilité ; la place reste réservée quand elle ne compte pas, pour aligner les colonnes.
private struct RainChanceLabel: View {
    @Environment(\.theme) private var theme
    let probability: Int?
    let format: FrenchFormat

    var body: some View {
        let chance = RainChance.shown(probability)
        HStack(spacing: 3) {
            Image(systemName: "drop.fill")
            Text(format.percent(Double(chance ?? 0)))
                .monospacedDigit()
        }
        .font(TotemFont.caption)
        .foregroundStyle(theme.colors.textMuted)
        .opacity(chance == nil ? 0 : 1)
    }
}

#if DEBUG
/// Captures de la page Météo dans le simulateur, qui ne sait pas faire glisser un doigt.
@MainActor
enum WeatherDebugLaunch {
    /// `-TotemWeatherHourOffset 8` : la bande des heures part de sa neuvième colonne.
    static func scrollHours(items: [HourStripItem], to set: (HourStripItem.ID) -> Void) async {
        let offset = UserDefaults.standard.integer(forKey: "TotemWeatherHourOffset")
        guard offset > 0, items.indices.contains(offset) else { return }
        try? await Task.sleep(for: .seconds(1))
        set(items[offset].id)
    }
}
#endif
