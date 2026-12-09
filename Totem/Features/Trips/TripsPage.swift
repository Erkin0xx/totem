import MapKit
import SwiftUI

/// Page Trajets (V2) : métro Tisséo à gauche, carte du trafic et temps de trajet à droite.
struct TripsPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Les décomptes se recalculent toutes les 15 s, sans appel réseau.
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let transit = services.transit
            let format = FrenchFormat(time: services.environment.time)
            PageScaffold(title: "Trajets", mode: transit.mode) {
                TransitFreshness(now: context.date, format: format)
            } content: {
                HStack(alignment: .top, spacing: theme.space.gutter) {
                    FlatGlassScrollView {
                        VStack(alignment: .leading, spacing: theme.space.gutter) {
                            TransitDeparturesSection(now: context.date, format: format)
                        }
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: 440)

                    // Sans défilement : la colonne s'arrête au-dessus de la poignée du dock, comme la dernière
                    // ligne des listes, pour que ni les destinations ni les mentions de la carte ne passent dessous.
                    VStack(spacing: theme.space.gutter) {
                        TrafficMapCard(isShown: isShown)
                        TravelTimesCard(now: context.date, format: format)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.bottom, DockMetrics.handleClearance)
                }
            }
        }
        .refreshesTransit(on: .trips)
        .task(id: isShown) {
            guard isShown else { return }
            let clock = services.environment.clock
            while !Task.isCancelled {
                await services.travelTimes.refresh(from: services.settings.value.weather.coordinates,
                                                   to: services.settings.value.screens.wazeDestinations, force: false)
                do {
                    try await clock.sleep(for: .seconds(60))
                } catch {
                    return
                }
            }
        }
    }

    private var isShown: Bool {
        let router = services.router
        return TransitPolicy.isVisible(TransitVisibility(
            isAppActive: scenePhase == .active,
            isPageShown: router.page == .trips,
            hasCoveringScreen: router.screen != nil,
            isBlackout: router.isBlackout,
            isGoodNight: services.modes.isActive(.goodNight)
        ))
    }
}

/// « À jour », « il y a 4 min », et le bouton Actualiser.
private struct TransitFreshness: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let now: Date
    let format: FrenchFormat
    @State private var isRefreshing = false

    var body: some View {
        let transit = services.transit
        if let board = transit.board {
            let age = now.timeIntervalSince(board.fetchedAt)
            let stale = age > TransitPolicy.staleAfter
            // Seul le toucher annonce la mise à jour : la relève automatique, toutes les quelques secondes, ferait
            // clignoter le texte.
            let isLoading = isRefreshing
            HStack(spacing: theme.space.iconGap) {
                if stale && !isLoading {
                    Image(systemName: "wifi.slash").foregroundStyle(theme.colors.warning)
                }
                Text(isLoading ? "Mise à jour…" : (stale ? "Mis à jour à \(format.clock(board.fetchedAt))" : "À jour"))
                    .font(TotemFont.status.monospacedDigit())
                    .foregroundStyle(stale && !isLoading ? theme.colors.warning : theme.colors.textMuted)
            }
            .accessibilityElement(children: .combine)
            Button {
                isRefreshing = true
                Task {
                    await services.transit.refresh(force: true)
                    isRefreshing = false
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .accessibilityLabel("Actualiser les passages")
        }
    }
}

// MARK: Métro

private struct TransitDeparturesSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let transit = services.transit
        if case .notConfigured(let message) = transit.health {
            Card {
                VStack(alignment: .leading, spacing: theme.space.grid) {
                    CardLabel("Métro et tram")
                    Text(message)
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("La clé Tisséo se demande par mail à opendata@tisseo.fr.")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Ouvrir les Réglages") { services.router.presentSettings(.trips) }
                        .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                }
            }
        } else if let board = transit.board {
            let choices = transit.choices
            let groups = TransitRules.groups(board.departures, stops: choices, now: now)
            let lines = TransitRules.followedLines(stops: choices, departures: board.departures)
            let disruptions = TransitRules.relevantDisruptions(board.disruptions, lines: lines)
            ForEach(choices) { choice in
                StopCard(stop: choice.stop, groups: groups.filter { $0.stopId == choice.stop.id }, now: now, format: format)
            }
            if case .stale(let message) = transit.status {
                Text(message)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.warning)
            }
            DisruptionsCard(disruptions: disruptions)
        } else if case .failed(let message) = transit.status {
            Card {
                ErrorNote(message: "Passages indisponibles. \(message)") {
                    Task { await services.transit.refresh(force: true) }
                }
            }
        } else {
            Skeleton(height: 220)
            Skeleton(height: 120)
        }
    }
}

private struct StopCard: View {
    @Environment(\.theme) private var theme
    let stop: TransitStop
    let groups: [TransitGroup]
    let now: Date
    let format: FrenchFormat

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                CardLabel(stop.name)
                    .accessibilityAddTraits(.isHeader)
                if groups.isEmpty {
                    Text("Aucun passage dans les prochaines heures.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(minHeight: 44, alignment: .leading)
                } else {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        if index > 0 { Divider().overlay(theme.colors.border) }
                        TransitGroupRow(group: group, now: now, format: format)
                    }
                }
            }
        }
    }
}

private struct DisruptionsCard: View {
    @Environment(\.theme) private var theme
    let disruptions: [TransitDisruption]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                CardLabel("Info trafic")
                    .accessibilityAddTraits(.isHeader)
                if disruptions.isEmpty {
                    Label("Aucune perturbation sur ces lignes", systemImage: "checkmark.circle")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                } else {
                    ForEach(disruptions.prefix(4)) { disruption in
                        TransitDisruptionRow(disruption: disruption)
                    }
                }
            }
        }
    }
}

// MARK: Trafic

/// Carte Apple Plans avec le trafic, centrée sur la maison. La carte n'existe que quand la page
/// est affichée : sur l'A10, une carte gardée en mémoire hors écran coûte cher.
private struct TrafficMapCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let isShown: Bool
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        let home = services.settings.value.weather.coordinates
        let destinations = services.settings.value.screens.wazeDestinations
        ZStack(alignment: .topLeading) {
            if isShown {
                Map(position: $position, interactionModes: [.pan, .zoom]) {
                    Marker("Maison", systemImage: "house.fill", coordinate: home.tripsCoordinate)
                        .tint(theme.colors.accent)
                    ForEach(destinations) { destination in
                        Marker(destination.name, systemImage: "car.fill", coordinate: destination.coordinates.tripsCoordinate)
                            .tint(theme.colors.warning)
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll, showsTraffic: true))
                .mapControls { MapScaleView() }
                .onAppear { position = Self.homeCamera(home) }
                .onChange(of: home) { _, value in position = Self.homeCamera(value) }
            } else {
                theme.colors.surface2
            }
            HStack(alignment: .top, spacing: 8) {
                CardLabel("Trafic autour de la maison")
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(theme.colors.elevated.opacity(0.9), in: Capsule())
                    .padding(.top, 12)
                Spacer()
                Button {
                    position = Self.homeCamera(home)
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.colors.text)
                        .frame(width: 44, height: 44)
                        .background(theme.colors.elevated, in: Circle())
                        .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recentrer sur la maison")
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(.rect(cornerRadius: theme.shape.cardRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Carte du trafic autour de la maison")
    }

    /// Une douzaine de kilomètres autour de la maison : la rocade et les grands axes.
    private static func homeCamera(_ home: Coordinates) -> MapCameraPosition {
        .region(MKCoordinateRegion(center: home.tripsCoordinate, latitudinalMeters: 12_000, longitudinalMeters: 12_000))
    }
}

private struct TravelTimesCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let now: Date
    let format: FrenchFormat
    @State private var feedback: String?
    @State private var feedbackTask: Task<Void, Never>?
    @State private var sendingId: WazeDestination.ID?

    var body: some View {
        let destinations = Array(services.settings.value.screens.wazeDestinations.prefix(TravelTimePolicy.maxDestinations))
        let travel = services.travelTimes
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack {
                    CardLabel(feedback ?? "En voiture, maintenant")
                        .accessibilityAddTraits(.updatesFrequently)
                    Spacer()
                    DemoBadgeIfNeeded(mode: travel.mode)
                }
                if destinations.isEmpty {
                    HStack(spacing: theme.space.grid) {
                        Text("Aucune destination")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                        Spacer(minLength: 0)
                        Button("Ajouter") { services.router.presentSettings(.waze) }
                            .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                            .accessibilityLabel("Ajouter une destination dans Réglages, Trajets, Destinations Waze")
                    }
                } else {
                    let columns = [GridItem(.flexible(), spacing: theme.space.grid), GridItem(.flexible(), spacing: theme.space.grid)]
                    LazyVGrid(columns: columns, spacing: theme.space.grid) {
                        ForEach(destinations) { destination in
                            Button {
                                Task { await send(destination) }
                            } label: {
                                DestinationTile(destination: destination, estimate: travel.estimates[destination.id],
                                                status: travel.status, isSending: sendingId == destination.id,
                                                now: now, format: format)
                            }
                            .buttonStyle(TileButtonStyle())
                            .disabled(sendingId == destination.id)
                            .accessibilityHint("Envoie le trajet Waze à l'iPhone")
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func send(_ destination: WazeDestination) async {
        sendingId = destination.id
        defer { sendingId = nil }
        do {
            try await services.notifier.send(NotificationMessages.waze(destination))
            show("Trajet envoyé à l'iPhone : \(destination.name)")
        } catch {
            show(error.localizedDescription)
        }
    }

    private func show(_ text: String) {
        feedback = text
        feedbackTask?.cancel()
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            feedback = nil
        }
    }
}

/// Destination : nom, durée en grand, arrivée (ou heure du calcul si l'estimation date), et le picto d'envoi
/// vers l'iPhone, remplacé par un sablier pendant l'envoi.
private struct DestinationTile: View {
    @Environment(\.theme) private var theme
    let destination: WazeDestination
    let estimate: TravelEstimate?
    let status: FetchStatus
    let isSending: Bool
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let isStale = estimate.map { now.timeIntervalSince($0.computedAt) > TravelTimePolicy.staleAfter } ?? false
        HStack(spacing: theme.space.iconGap) {
            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                if let estimate {
                    Text(TravelTimeFormat.duration(estimate.seconds))
                        .font(theme.typography.value)
                        .tracking(theme.typography.valueTracking)
                        .foregroundStyle(isStale ? theme.colors.textMuted : theme.colors.text)
                        .lineLimit(1)
                    Text(TravelTimeFormat.caption(estimate, now: now, format: format))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                } else {
                    Text(status == .loading || status == .idle ? "Calcul…" : "Indisponible")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: isSending ? "hourglass" : "iphone.and.arrow.forward")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 28)
        }
        .padding(theme.space.grid)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

fileprivate extension Coordinates {
    var tripsCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
