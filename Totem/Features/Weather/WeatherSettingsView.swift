import SwiftUI

/// Lieu de la météo : nom affiché et coordonnées (quartier Hippodrome par défaut).
struct WeatherSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var placeName = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var message: String?
    @State private var retryNote: String?
    @State private var cityQuery = ""
    @State private var cityResults: [WeatherPlace] = []
    @State private var cityMessage: String?

    var body: some View {
        let weather = services.weather
        let format = FrenchFormat(time: services.environment.time)
        Form {
            Section {
                TextField("Nom du lieu", text: $placeName)
                    .frame(minHeight: theme.space.minTouch)
                LabeledContent("Latitude") {
                    TextField("43,5975", text: $latitude)
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                }
                .frame(minHeight: theme.space.minTouch)
                LabeledContent("Longitude") {
                    TextField("1,4122", text: $longitude)
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                }
                .frame(minHeight: theme.space.minTouch)
                Button("Enregistrer et actualiser") { save() }
                    .frame(minHeight: theme.space.minTouch)
                Button("Revenir au quartier Hippodrome") {
                    fill(WeatherSettings())
                    save()
                }
                .frame(minHeight: theme.space.minTouch)
            } header: {
                Text("Lieu")
            } footer: {
                if let message {
                    Text(message)
                } else {
                    Text("Coordonnées en degrés décimaux, par exemple 43,5975 et 1,4122.")
                }
            }

            ExtraPlaceSection(query: $cityQuery, results: $cityResults, message: $cityMessage)

            Section {
                LabeledContent("Source", value: weather.mode.label)
                if let snapshot = weather.snapshot {
                    LabeledContent("Données", value: WeatherFreshness.text(status: weather.status, fetchedAt: snapshot.fetchedAt,
                                                                           now: services.environment.clock.now, format: format))
                }
                if let detail = weather.health.message {
                    Text(detail).foregroundStyle(.secondary)
                }
                Button("Actualiser maintenant") {
                    retryNote = WeatherFreshness.retryText(retryAt: weather.retryAt, now: services.environment.clock.now)
                    Task {
                        await services.weather.refresh(force: true)
                        try? await Task.sleep(for: .seconds(4))
                        retryNote = nil
                    }
                }
                .frame(minHeight: theme.space.minTouch)
                if let retryNote {
                    Text(retryNote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Données")
            } footer: {
                Text("Prévisions toutes les 15 minutes, pluie dans l'heure toutes les 5 minutes. Weather data by Open-Meteo.com.")
            }
        }
        .onAppear { fill(services.settings.value.weather) }
    }

    private func fill(_ settings: WeatherSettings) {
        placeName = settings.placeName
        latitude = Self.text(settings.coordinates.latitude)
        longitude = Self.text(settings.coordinates.longitude)
    }

    private func save() {
        guard let lat = Self.number(latitude), (-90...90).contains(lat),
              let lon = Self.number(longitude), (-180...180).contains(lon) else {
            message = "Coordonnées invalides : latitude entre -90 et 90, longitude entre -180 et 180."
            return
        }
        var settings = services.settings.value.weather
        settings.coordinates = Coordinates(latitude: lat, longitude: lon)
        settings.placeName = placeName.nonEmptyTrimmed ?? WeatherSettings().placeName
        services.settings.value.weather = settings
        message = "Enregistré."
        let store = services.settings
        let namer = PlaceNamerFactory.make(mode: services.weather.mode)
        Task {
            await services.weather.refresh(force: true)
            await WeatherPlaceRules.nameIfNeeded(store, namer: namer)
            placeName = store.value.weather.placeName
        }
    }

    private static func text(_ value: Double) -> String {
        "\(value)".replacingOccurrences(of: ".", with: ",")
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }
}

/// Ville suivie en plus des destinations Waze, cherchée par son nom (géocodage Open-Meteo).
private struct ExtraPlaceSection: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Binding var query: String
    @Binding var results: [WeatherPlace]
    @Binding var message: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        Section {
            if let place = services.settings.value.weather.extraPlace {
                LabeledContent("Ville suivie", value: place.name)
                    .frame(minHeight: theme.space.minTouch)
                Button("Ne plus suivre \(place.name)", role: .destructive) {
                    services.settings.value.weather.extraPlace = nil
                }
                .frame(minHeight: theme.space.minTouch)
            }
            HStack {
                TextField("Nom de la ville", text: $query)
                    .autocorrectionDisabled()
                    .onSubmit { search() }
                // Sans style sans bordure, toute la ligne du formulaire réagirait au toucher.
                Button("Chercher") { search() }
                    .buttonStyle(.borderless)
                    .disabled(query.trimmingCharacters(in: .whitespaces).count < 2)
            }
            .frame(minHeight: theme.space.minTouch)
            ForEach(Array(results.enumerated()), id: \.offset) { _, place in
                Button {
                    services.settings.value.weather.extraPlace = place
                    results = []
                    query = ""
                    message = exclusionNote(place) ?? "\(place.name) ajoutée à l'onglet Radar et destinations."
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).foregroundStyle(theme.colors.text)
                        if let detail = place.detail {
                            Text(detail).font(.footnote).foregroundStyle(theme.colors.textMuted)
                        }
                    }
                }
                .frame(minHeight: theme.space.minTouch)
            }
        } header: {
            Text("Ville en plus")
        } footer: {
            Text(message ?? services.settings.value.weather.extraPlace.flatMap(exclusionNote) ?? "Prévisions du jour et du lendemain, à côté des destinations Waze, dans l'onglet Radar et destinations.")
        }
    }

    private func exclusionNote(_ place: WeatherPlace) -> String? {
        DestinationPlaces.exclusionNote(extra: place, destinations: services.settings.value.screens.wazeDestinations)
    }

    /// Une nouvelle recherche annule la précédente : une réponse lente ne remplace pas la plus récente.
    private func search() {
        let name = query
        message = nil
        searchTask?.cancel()
        searchTask = Task {
            do {
                let found = try await services.weatherExtras.destinations.search(name)
                guard !Task.isCancelled else { return }
                results = found
                if found.isEmpty { message = "Aucune ville trouvée pour « \(name) »." }
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                message = "Recherche impossible : \(error.localizedDescription)"
            }
        }
    }
}
