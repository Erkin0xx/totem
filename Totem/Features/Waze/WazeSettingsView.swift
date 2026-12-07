import SwiftUI

/// Destinations Waze : ajouter, renommer, ordonner, supprimer.
struct WazeSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var name = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var error: String?

    var body: some View {
        let destinations = services.settings.value.screens.wazeDestinations
        Form {
            Section {
                if destinations.isEmpty {
                    Text("Aucune destination : la carte « Partir » reste cachée sur l'accueil.")
                        .foregroundStyle(theme.colors.textMuted)
                }
                ForEach(destinations) { destination in
                    DestinationRow(destination: destination) { renamed in
                        update(destination.id) { $0.name = renamed }
                    }
                }
                .onMove { source, target in
                    services.settings.value.screens.wazeDestinations.move(fromOffsets: source, toOffset: target)
                }
                .onDelete { offsets in
                    services.settings.value.screens.wazeDestinations.remove(atOffsets: offsets)
                }
            } header: {
                HStack {
                    Text("Destinations")
                    Spacer()
                    if !destinations.isEmpty { EditButton() }
                }
            } footer: {
                Text("Dans l'ordre des boutons de l'accueil. Un toucher envoie une notification ntfy ; sur l'iPhone, la toucher lance Waze.")
            }

            Section {
                TextField("Nom (Limoges, Bureau...)", text: $name)
                    .frame(minHeight: 44)
                TextField("Latitude (43.5975)", text: $latitude)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                    .onChange(of: latitude) { _, text in splitPastedPair(text) }
                TextField("Longitude (1.4122)", text: $longitude)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                Button("Ajouter") { add() }
                    .disabled(name.nonEmptyTrimmed == nil || latitude.isEmpty || longitude.isEmpty)
                    .frame(minHeight: 44)
                if let error {
                    Text(error).foregroundStyle(theme.colors.danger)
                }
            } header: {
                Text("Nouvelle destination")
            } footer: {
                Text("Coordonnées en degrés décimaux, point ou virgule. Dans Plans, un appui long sur le lieu les affiche ; coller « 43.5975, 1.4122 » dans Latitude remplit les deux champs.")
            }
        }
    }

    private func splitPastedPair(_ text: String) {
        guard text.contains(where: { $0 == " " || $0 == ";" }) || text.filter({ $0 == "," }).count > 1,
              let pair = WazeRules.parsePair(text) else { return }
        latitude = WazeRules.decimal(pair.latitude)
        longitude = WazeRules.decimal(pair.longitude)
    }

    private func add() {
        guard let cleanName = name.nonEmptyTrimmed else { return }
        guard let lat = WazeRules.parseCoordinate(latitude, isLatitude: true) else {
            error = "Latitude illisible : un nombre entre -90 et 90."
            return
        }
        guard let lon = WazeRules.parseCoordinate(longitude, isLatitude: false) else {
            error = "Longitude illisible : un nombre entre -180 et 180."
            return
        }
        services.settings.value.screens.wazeDestinations.append(
            WazeDestination(name: cleanName, coordinates: Coordinates(latitude: lat, longitude: lon)))
        name = ""
        latitude = ""
        longitude = ""
        error = nil
    }

    private func update(_ id: WazeDestination.ID, _ change: (inout WazeDestination) -> Void) {
        guard let index = services.settings.value.screens.wazeDestinations.firstIndex(where: { $0.id == id }) else { return }
        change(&services.settings.value.screens.wazeDestinations[index])
    }
}

private struct DestinationRow: View {
    @Environment(\.theme) private var theme
    let destination: WazeDestination
    let rename: (String) -> Void
    @State private var name = ""

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "car.fill")
                .foregroundStyle(theme.colors.textMuted)
                .accessibilityHidden(true)
            TextField("Nom", text: $name)
                .onSubmit { commit() }
                .onChange(of: name) { _, _ in commit() }
            Spacer()
            Text("\(WazeRules.decimal(destination.coordinates.latitude)), \(WazeRules.decimal(destination.coordinates.longitude))")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
        }
        .frame(minHeight: 44)
        .onAppear { name = destination.name }
    }

    private func commit() {
        if let clean = name.nonEmptyTrimmed, clean != destination.name { rename(clean) }
    }
}
