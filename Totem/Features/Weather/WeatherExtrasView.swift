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
}

/// Sélecteur d'onglet à grosses cibles, lisible de loin (le segmenté système est trop petit).
struct WeatherTabSwitch: View {
    @Environment(\.theme) private var theme
    @Binding var tab: WeatherTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WeatherTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Text(item.title)
                        .font(TotemFont.bodyBold)
                        .foregroundStyle(item == tab ? theme.colors.text : theme.colors.textMuted)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(item == tab ? theme.colors.surface3 : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == tab ? .isSelected : [])
            }
        }
        .padding(4)
        .background(theme.colors.surface, in: Capsule())
        .frame(minHeight: theme.space.minTouch)
    }
}

/// Onglet « Radar et destinations ». Les appels ne partent que page visible, hors Veille, Bonne nuit et absence.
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
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                RadarCard(radar: extras.radar, home: services.settings.value.weather.coordinates, isActive: isActive)
                DestinationsCard(service: extras.destinations, places: places, isActive: isActive)
                    .frame(width: 370)
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 4) {
                Link(RainViewer.attribution, destination: RainViewer.attributionURL)
                    .foregroundStyle(theme.colors.accent)
                Text("· Weather data by Open-Meteo.com")
                    .foregroundStyle(theme.colors.textMuted)
            }
            .font(TotemFont.caption)
            .frame(maxWidth: .infinity, alignment: .center)
        }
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
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    header(frames: frames, now: context.date, format: format)
                    if let catalog = radar.catalog, !frames.isEmpty {
                        // Aucune MKMapView ne reste en vie sous la Veille, Bonne nuit, l'écran noir ou en arrière-plan.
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

    private func header(frames: [RadarFrame], now: Date, format: FrenchFormat) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                CardLabel("Radar de pluie")
                if frames.indices.contains(playback.index) {
                    let stale = RadarFrameSelection.isStale(frames, now: now)
                    Text(RadarText.frameLabel(frames[playback.index], now: now, format: format)
                         + (stale && playback.isOnLatest ? ", radar en retard" : ""))
                        .font(TotemFont.tileName)
                        .monospacedDigit()
                        .foregroundStyle(stale ? theme.colors.warning : theme.colors.text)
                }
                if RadarTileHealth.isIncomplete(lastFailure: radar.lastTileFailure, now: now) {
                    Text("Radar incomplet")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.warning)
                }
            }
            Spacer()
            Button {
                toggle(frameCount: frames.count)
            } label: {
                Label(playback.isPlaying ? "Arrêter" : "Animer", systemImage: playback.isPlaying ? "stop.fill" : "play.fill")
            }
            .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
            .disabled(frames.count < 2)
            .accessibilityLabel(playback.isPlaying ? "Arrêter l'animation du radar" : "Animer la dernière heure du radar")
        }
    }

    private func timeline(frames: [RadarFrame], format: FrenchFormat) -> some View {
        HStack(spacing: 6) {
            Text(frames.first.map { format.clock($0.time) } ?? "")
            ForEach(Array(frames.enumerated()), id: \.element.path) { index, frame in
                Capsule()
                    .fill(index == playback.index ? theme.colors.accent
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
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        CardLabel("Destinations")
                        Spacer()
                        if let forecasts = service.forecasts, !places.isEmpty {
                            Text(WeatherFreshness.text(status: service.status, fetchedAt: forecasts.fetchedAt,
                                                       now: context.date, format: format))
                                .font(TotemFont.caption)
                                .foregroundStyle(WeatherFreshness.isOffline(status: service.status, fetchedAt: forecasts.fetchedAt,
                                                                            now: context.date)
                                                 ? theme.colors.warning : theme.colors.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    content(now: context.date, format: format)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    @ViewBuilder
    private func content(now: Date, format: FrenchFormat) -> some View {
        if places.isEmpty {
            Text("Aucune destination. Les destinations Waze et la ville choisie dans les Réglages de la météo s'affichent ici.")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Ouvrir les Réglages") { services.router.present(.settings) }
                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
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
                            Divider().overlay(theme.colors.border)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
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
                Text(DestinationRowContent.unavailableText)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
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
        VStack(alignment: .leading, spacing: 3) {
            Text(format.relativeDay(day.date, now: now))
                .font(TotemFont.captionBold)
                .foregroundStyle(theme.colors.textMuted)
                .lineLimit(1)
            HStack(alignment: .center, spacing: 8) {
                WeatherSymbol(code: day.weatherCode, size: 22)
                Text(format.temperature(day.maxC))
                    .font(TotemFont.tileName)
                    .foregroundStyle(theme.colors.text)
                Text(format.temperature(day.minC))
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
            }
            .monospacedDigit()
            Text(DestinationText.rain(day, format: format))
                .font(TotemFont.caption)
                .foregroundStyle(day.precipitationMm.map { $0 >= DestinationText.rainThresholdMm } == true
                                 ? theme.colors.accent : theme.colors.textMuted)
                .lineLimit(1)
            if let wind = DestinationText.wind(day) {
                Text(wind)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}
