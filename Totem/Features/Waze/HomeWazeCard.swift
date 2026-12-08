import SwiftUI

/// Carte d'accueil « Partir » : un bouton par destination, qui envoie le trajet Waze vers l'iPhone.
/// Picto plutôt que légende ; l'envoi réussi s'affiche dans le bouton touché (coche), une erreur en légende.
/// Invisible tant qu'aucune destination n'est réglée.
struct HomeWazeCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var sentId: WazeDestination.ID?
    @State private var error: String?
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let destinations = services.settings.value.screens.wazeDestinations
        if !destinations.isEmpty {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        CardSymbol("car.fill", label: "Partir avec Waze")
                        if let error {
                            CardLabel(error)
                                .lineLimit(1)
                        }
                        Spacer()
                        DemoBadgeIfNeeded(mode: services.notifier.mode)
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(destinations) { destination in
                                let sent = sentId == destination.id
                                Button {
                                    Task { await send(destination) }
                                } label: {
                                    Label(destination.name, systemImage: sent ? "checkmark" : "car.fill")
                                        .lineLimit(1)
                                }
                                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                                .accessibilityLabel(sent ? "Trajet vers \(destination.name) envoyé à l'iPhone"
                                                         : "Envoyer le trajet vers \(destination.name) à l'iPhone")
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
            show(sent: destination.id, error: nil)
        } catch {
            show(sent: nil, error: error.localizedDescription)
        }
    }

    private func show(sent: WazeDestination.ID?, error: String?) {
        sentId = sent
        self.error = error
        feedbackTask?.cancel()
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            sentId = nil
            self.error = nil
        }
    }
}
