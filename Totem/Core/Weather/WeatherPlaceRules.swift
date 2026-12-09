import Foundation

/// Nom du lieu dont viennent les prévisions, affiché à côté du titre de la page Météo.
enum WeatherPlaceRules {
    /// Les prévisions de démo ne viennent d'aucun lieu réglé : un nom fixe, pour ne pas laisser croire le contraire.
    static let demoName = "Toulouse"

    static func label(placeName: String, mode: ServiceMode) -> String? {
        if mode == .demo { return demoName }
        return placeName.nonEmptyTrimmed
    }

    /// Le nom est à retrouver par géocodage inverse quand il est vide ou encore celui par défaut alors que les
    /// coordonnées ne sont plus celles du quartier Hippodrome : sinon la page afficherait un lieu faux.
    static func needsGeocoding(placeName: String, coordinates: Coordinates) -> Bool {
        let name = placeName.nonEmptyTrimmed
        guard name == nil || name == WeatherSettings().placeName else { return false }
        return coordinates != .defaultHome
    }

    /// Ce que le géocodage inverse rend de plus parlant : la commune, puis le quartier, puis la région.
    static func geocodedName(locality: String?, subLocality: String?, administrativeArea: String?) -> String? {
        let locality = locality?.nonEmptyTrimmed
        let sub = subLocality?.nonEmptyTrimmed
        if let locality, let sub, sub != locality { return "\(locality), \(sub)" }
        return locality ?? sub ?? administrativeArea?.nonEmptyTrimmed
    }

    /// Après l'enregistrement de nouvelles coordonnées : nomme le lieu par géocodage inverse si besoin, une seule
    /// fois. Le résultat n'est écrit que si les réglages n'ont pas changé entre-temps (autre enregistrement).
    @MainActor
    static func nameIfNeeded(_ store: SettingsStore, namer: any PlaceNamer) async {
        let saved = store.value.weather
        guard needsGeocoding(placeName: saved.placeName, coordinates: saved.coordinates) else { return }
        let name: String?
        do {
            name = try await namer.name(for: saved.coordinates)
        } catch {
            Log.weather.notice("Nom du lieu introuvable : \(error.localizedDescription, privacy: .public)")
            return
        }
        guard let name, store.value.weather == saved else { return }
        store.value.weather.placeName = name
        Log.weather.info("Lieu de la météo nommé par géocodage")
    }
}
