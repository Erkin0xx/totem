import SwiftUI

/// Onglets de la page Météo : les prévisions de la V1, et le radar avec les destinations.
enum WeatherTab: String, CaseIterable, Identifiable {
    case forecast, radar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .forecast: "Prévisions"
        case .radar: "Radar et destinations"
        }
    }

    var systemImage: String {
        switch self {
        case .forecast: "cloud.sun.fill"
        case .radar: "map.fill"
        }
    }
}

/// Sélecteur d'onglet en pictos, à grosses cibles (le segmenté système est trop petit). Le titre va à VoiceOver.
struct WeatherTabSwitch: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    @Binding var tab: WeatherTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WeatherTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(item == tab ? theme.colors.text : theme.colors.textMuted)
                        .frame(width: 64, height: 44)
                        .background {
                            if item == tab {
                                Capsule()
                                    .fill(theme.colors.surface3)
                                    .matchedGeometryEffect(id: "selection", in: selection)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == tab ? .isSelected : [])
            }
        }
        .padding(4)
        .background(theme.colors.surface, in: Capsule())
        .frame(minHeight: theme.space.minTouch)
        // Sur le fond de la page, pas sur du verre : la pastille peut glisser d'un onglet à l'autre.
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: tab)
    }
}

/// Onglet « Radar et destinations ». Les appels ne partent que page visible, hors Bonne nuit et absence.
struct WeatherExtrasView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let router = services.router
        let isActive = WeatherExtrasVisibility.isActive(page: router.page, screen: router.screen,
                                                        isBlackout: router.isBlackout, isSceneActive: scenePhase == .active)
        let extras = services.weatherExtras
        let places = places(mode: extras.destinations.mode)
        VStack(spacing: theme.space.grid) {
            HStack(alignment: .top, spacing: theme.space.gutter) {
                RadarCard(radar: extras.radar, home: services.settings.value.weather.coordinates, isActive: isActive)
                DestinationsCard(service: extras.destinations, places: places, isActive: isActive)
                    .frame(width: 370)
            }
            .frame(maxHeight: .infinity)
            // Mentions exigées par RainViewer et par la licence d'Open-Meteo (CC BY 4.0).
            HStack(spacing: 4) {
                Link(RainViewer.attribution, destination: RainViewer.attributionURL)
                    .foregroundStyle(theme.colors.textMuted)
                Text("·")
                    .foregroundStyle(theme.colors.textTertiary)
                Link(OpenMeteo.attribution, destination: OpenMeteo.attributionURL)
                    .foregroundStyle(theme.colors.textMuted)
            }
            .font(TotemFont.caption)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        // Sans défilement : le lien de RainViewer reste au-dessus de la zone de la poignée du dock.
        .padding(.bottom, DockMetrics.handleClearance)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await extras.radar.tiles.purge() }
        }
        .onDisappear {
            Task { await extras.radar.tiles.setActive(false) }
        }
        .task(id: RefreshKey(isActive: isActive, places: places)) {
            // Page inactive : plus aucune tuile ne part, celles en cours sont annulées et le cache vidé.
            await extras.radar.tiles.setActive(isActive)
            guard isActive else { return }
            while !Task.isCancelled {
                await extras.radar.refresh(isVisible: true, force: false)
                await extras.destinations.refresh(places: places, isVisible: true, force: false)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func places(mode: ServiceMode) -> [WeatherPlace] {
        let settings = services.settings.value
        let places = DestinationPlaces.places(destinations: settings.screens.wazeDestinations, extra: settings.weather.extraPlace)
        if places.isEmpty, mode == .demo { return DemoDestinationWeatherService.samplePlaces }
        return places
    }

    private struct RefreshKey: Equatable {
        var isActive: Bool
        var places: [WeatherPlace]
    }
}

// MARK: Radar

private struct RadarCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppServices.self) private var services
    let radar: any RadarService
    let home: Coordinates
    let isActive: Bool
    @State private var playback = RadarPlayback(frameCount: 0)
    @State private var playTask: Task<Void, Never>?
    @State private var retryNote: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let format = FrenchFormat(time: services.environment.time)
            let frames = radar.catalog.map { RadarFrameSelection.frames($0, now: context.date) } ?? []
            Card {
                VStack(alignment: .leading, spacing: theme.space.grid) {
                    header(frames: frames, now: context.date, format: format)
                    if let catalog = radar.catalog, !frames.isEmpty {
                        // Aucune MKMapView ne reste en vie sous Bonne nuit, l'écran noir ou en arrière-plan.
                        if isActive {
                            RadarMapView(home: home, host: catalog.host, frames: frames, index: playback.index,
                                         source: radar.tiles, isDark: theme.colorScheme == .dark)
                                .clipShape(.rect(cornerRadius: theme.shape.controlRadius))
                                .accessibilityLabel("Carte du radar de pluie autour de la maison")
                        } else {
                            RoundedRectangle(cornerRadius: theme.shape.controlRadius)
                                .fill(theme.colors.surface2)
                        }
                        timeline(frames: frames, format: format)
                    } else if case .failed(let message) = radar.status {
                        ErrorNote(message: "Radar indisponible. \(message)" + (retryNote.map { " \($0)." } ?? "")) {
                            retry()
                        }
                        Spacer()
                    } else {
                        Skeleton(height: 300)
                        Spacer()
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .onChange(of: frames.map(\.path)) { _, paths in
                playTask?.cancel()
                playback.reset(frameCount: paths.count)
            }
            .onAppear { playback.reset(frameCount: frames.count) }
        }
        .onChange(of: isActive) { _, active in
            guard !active else { return }
            playTask?.cancel()
            playback.enforce(isVisible: false)
        }
        .onDisappear {
            playTask?.cancel()
            playback.stop()
        }
    }

    /// Heure de l'image affichée en chiffres ; un picto d'alerte si le radar est en retard ou incomplet.
    private func header(frames: [RadarFrame], now: Date, format: FrenchFormat) -> some View {
        HStack(spacing: theme.space.grid) {
            Image(systemName: "cloud.rain.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
                .accessibilityHidden(true)
            if frames.indices.contains(playback.index) {
                let frame = frames[playback.index]
                Text(format.clock(frame.time))
                    .font(theme.typography.title.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
                    .accessibilityLabel("Radar de pluie, " + RadarText.frameLabel(frame, now: now, format: format))
            }
            let warnings = warnings(frames: frames, now: now)
            if !warnings.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.warning)
                    .accessibilityLabel(warnings.joined(separator: ", "))
            }
            Spacer()
            RoundIconButton(systemImage: playback.isPlaying ? "stop.fill" : "play.fill",
                            label: playback.isPlaying ? "Arrêter l'animation du radar" : "Animer la dernière heure du radar",
                            kind: .secondary) {
                toggle(frameCount: frames.count)
            }
            .disabled(frames.count < 2)
        }
    }

    private func warnings(frames: [RadarFrame], now: Date) -> [String] {
        var warnings: [String] = []
        if playback.isOnLatest, RadarFrameSelection.isStale(frames, now: now) { warnings.append("Radar en retard") }
        if RadarTileHealth.isIncomplete(lastFailure: radar.lastTileFailure, now: now) { warnings.append("Radar incomplet") }
        return warnings
    }

    private func timeline(frames: [RadarFrame], format: FrenchFormat) -> some View {
        HStack(spacing: 6) {
            Text(frames.first.map { format.clock($0.time) } ?? "")
            ForEach(Array(frames.enumerated()), id: \.element.path) { index, frame in
                Capsule()
                    .fill(index == playback.index ? theme.colors.text
                          : (frame.isForecast ? theme.colors.surface2 : theme.colors.surface3))
                    .frame(height: 6)
            }
            Text(frames.last.map { format.clock($0.time) } ?? "")
        }
        .font(TotemFont.caption)
        .monospacedDigit()
        .foregroundStyle(theme.colors.textMuted)
        .accessibilityHidden(true)
    }

    private func retry() {
        retryNote = WeatherFreshness.retryText(retryAt: radar.retryAt, now: services.environment.clock.now)
        Task {
            await radar.refresh(isVisible: isActive, force: true)
            try? await Task.sleep(for: .seconds(4))
            retryNote = nil
        }
    }

    private func toggle(frameCount: Int) {
        playTask?.cancel()
        if playback.isPlaying {
            playback.stop()
            return
        }
        guard isActive else { return }
        playback.reset(frameCount: frameCount)
        playback.play()
        playTask = Task {
            var delay: Duration? = RadarPlayback.firstDelay
            while let wait = delay {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                delay = playback.step()
            }
        }
    }
}

// MARK: Destinations

private struct DestinationsCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppServices.self) private var services
    let service: any DestinationWeatherService
    let places: [WeatherPlace]
    let isActive: Bool
    @State private var retryNote: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let format = FrenchFormat(time: services.environment.time)
            Card {
                VStack(alignment: .leading, spacing: theme.space.grid) {
                    let offlineSince = offlineSince(now: context.date)
                    HStack(spacing: theme.space.iconGap) {
                        Image(systemName: "car.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(theme.colors.textMuted)
                        Spacer()
                        if let forecasts = offlineSince {
                            Image(systemName: "wifi.slash")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(theme.colors.textTertiary)
                            Text(format.clock(forecasts.fetchedAt))
                                .font(TotemFont.caption.monospacedDigit())
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                    .frame(minHeight: 28)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(offlineSince.map {
                        "Destinations, " + WeatherFreshness.spokenText(status: service.status, fetchedAt: $0.fetchedAt,
                                                                       now: context.date, format: format).lowercased()
                    } ?? "Destinations")
                    content(now: context.date, format: format)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    @ViewBuilder
    private func content(now: Date, format: FrenchFormat) -> some View {
        if places.isEmpty {
            Text("Aucune destination")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textTertiary)
            Button { services.router.presentSettings(.weather) } label: {
                Label("Réglages", systemImage: "gearshape.fill")
            }
            .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
            .accessibilityLabel("Ajouter une ville dans Réglages, Météo")
        } else if service.forecasts == nil, case .failed(let message) = service.status {
            ErrorNote(message: "Prévisions indisponibles. \(message)" + (retryNote.map { " \($0)." } ?? "")) {
                retry()
            }
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(places) { place in
                        let forecast = service.forecasts?.places.first { $0.place == place }
                        PlaceRow(place: place,
                                 row: DestinationRowContent.state(forecast: forecast, status: service.status, now: now, time: format.time),
                                 now: now, format: format)
                        if place != places.last {
                            Divider().overlay(theme.colors.separator)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    /// Prévisions affichées alors que le service est hors ligne ; nil si elles sont fraîches ou absentes.
    private func offlineSince(now: Date) -> DestinationForecasts? {
        guard let forecasts = service.forecasts, !places.isEmpty,
              WeatherFreshness.isOffline(status: service.status, fetchedAt: forecasts.fetchedAt, now: now) else { return nil }
        return forecasts
    }

    private func retry() {
        retryNote = WeatherFreshness.retryText(retryAt: service.retryAt, now: services.environment.clock.now)
        Task {
            await service.refresh(places: places, isVisible: isActive, force: true)
            try? await Task.sleep(for: .seconds(4))
            retryNote = nil
        }
    }
}

private struct PlaceRow: View {
    @Environment(\.theme) private var theme
    let place: WeatherPlace
    let row: DestinationRowContent
    let now: Date
    let format: FrenchFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(place.name)
                .font(TotemFont.tileName)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
            switch row {
            case .days(let days):
                HStack(alignment: .top, spacing: 12) {
                    ForEach(days) { day in
                        DayBlock(day: day, now: now, format: format)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            case .loading:
                Skeleton(height: 60)
            case .unavailable:
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.colors.textTertiary)
                    Text("--")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DestinationRowContent.unavailableText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DayBlock: View {
    @Environment(\.theme) private var theme
    let day: PlaceDayForecast
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let rain = DestinationRain.of(day)
        VStack(alignment: .leading, spacing: 4) {
            Text(format.relativeDay(day.date, now: now, short: true))
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(1)
            HStack(alignment: .center, spacing: theme.space.iconGap) {
                WeatherSymbol(code: day.weatherCode, size: 22)
                Text(format.temperature(day.maxC))
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.text)
                Text(format.temperature(day.minC))
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
            .monospacedDigit()
            .lineLimit(1)
            // La place reste réservée un jour sec, pour aligner les lignes.
            HStack(spacing: 4) {
                Image(systemName: "drop.fill")
                Text(rain?.value(format: format) ?? " ")
                    .monospacedDigit()
            }
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textMuted)
            .lineLimit(1)
            .opacity(rain == nil ? 0 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(rain))
    }

    private func spoken(_ rain: DestinationRain?) -> String {
        var text = "\(format.relativeDay(day.date, now: now)), \(WeatherCode.label(day.weatherCode).lowercased()), "
            + "de \(format.temperature(day.minC)) à \(format.temperature(day.maxC))"
        if let rain { text += ", \(rain.spoken(format: format))" }
        return text
    }
}
