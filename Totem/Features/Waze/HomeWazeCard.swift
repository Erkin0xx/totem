import SwiftUI

/// Carte d'accueil « Partir » : un bouton par destination, qui envoie le trajet Waze vers l'iPhone.
/// Invisible tant qu'aucune destination n'est réglée.
struct HomeWazeCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var feedback: String?
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let destinations = services.settings.value.screens.wazeDestinations
        if !destinations.isEmpty {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        CardLabel(feedback ?? "Partir avec Waze")
                        Spacer()
                        DemoBadgeIfNeeded(mode: services.notifier.mode)
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(destinations) { destination in
                                Button {
                                    Task { await send(destination) }
                                } label: {
                                    Label(destination.name, systemImage: "car.fill")
                                        .lineLimit(1)
                                }
                                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                                .accessibilityLabel("Envoyer le trajet vers \(destination.name) à l'iPhone")
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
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
