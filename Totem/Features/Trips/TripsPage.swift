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
                HStack(alignment: .top, spacing: 16) {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 16) {
                            TransitDeparturesSection(now: context.date, format: format)
                        }
                        .padding(.bottom, 8)
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: 440)

                    VStack(spacing: 16) {
                        TrafficMapCard(isShown: isShown)
                        TravelTimesCard(now: context.date, format: format)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

    var body: some View {
        let transit = services.transit
        if let board = transit.board {
            let age = now.timeIntervalSince(board.fetchedAt)
            let stale = age > TransitPolicy.staleAfter
            HStack(spacing: 8) {
                if stale {
                    Image(systemName: "wifi.slash").foregroundStyle(theme.colors.warning)
                }
                Text(stale ? "Mis à jour à \(format.clock(board.fetchedAt))" : "À jour")
                    .font(TotemFont.status)
                    .foregroundStyle(stale ? theme.colors.warning : theme.colors.textMuted)
            }
            .accessibilityElement(children: .combine)
            Button {
                Task { await services.transit.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
                VStack(alignment: .leading, spacing: 12) {
                    CardLabel("Métro et tram")
                    Text(message)
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("La clé Tisséo se demande par mail à opendata@tisseo.fr.")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                    Button("Ouvrir les Réglages") { services.router.present(.settings) }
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
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                CardLabel(stop.name)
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
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                CardLabel("Info trafic")
                if disruptions.isEmpty {
                    Label("Aucune perturbation sur ces lignes", systemImage: "checkmark.circle")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.positive)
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

    var body: some View {
        let destinations = Array(services.settings.value.screens.wazeDestinations.prefix(TravelTimePolicy.maxDestinations))
        let travel = services.travelTimes
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardLabel(feedback ?? "En voiture, maintenant")
                    Spacer()
                    DemoBadgeIfNeeded(mode: travel.mode)
                }
                if destinations.isEmpty {
                    Text("Ajouter des destinations dans Réglages, Destinations Waze.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(minHeight: theme.space.minTouch, alignment: .leading)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(destinations) { destination in
                            Button {
                                Task { await send(destination) }
                            } label: {
                                DestinationTile(destination: destination, estimate: travel.estimates[destination.id],
                                                status: travel.status, now: now, format: format)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Envoie le trajet Waze à l'iPhone")
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func send(_ destination: WazeDestination) async {
        do {
            try await services.notifier.send(NotificationMessages.waze(destination))
            show("Trajet envoyé : \(destination.name)")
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

private struct DestinationTile: View {
    @Environment(\.theme) private var theme
    let destination: WazeDestination
    let estimate: TravelEstimate?
    let status: FetchStatus
    let now: Date
    let format: FrenchFormat

    var body: some View {
        let isStale = estimate.map { now.timeIntervalSince($0.computedAt) > TravelTimePolicy.staleAfter } ?? false
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                if let estimate {
                    Text(TravelTimeFormat.duration(estimate.seconds))
                        .font(.system(size: 24, weight: .bold).monospacedDigit())
                        .foregroundStyle(isStale ? theme.colors.textMuted : theme.colors.text)
                        .lineLimit(1)
                    Text(isStale ? "estimation ancienne" : TravelTimeFormat.arrival(estimate.seconds, now: now, format: format))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                } else {
                    Text(status == .loading || status == .idle ? "Calcul..." : "Indisponible")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "iphone.and.arrow.forward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.colors.accent)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(theme.colors.surface2, in: .rect(cornerRadius: theme.shape.controlRadius))
        .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
        .accessibilityElement(children: .combine)
    }
}

fileprivate extension Coordinates {
    var tripsCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
