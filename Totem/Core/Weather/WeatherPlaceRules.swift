import Foundation

/// Nom du lieu dont viennent les prévisions, affiché à côté du titre de la page Météo.
enum WeatherPlaceRules {
    /// Les prévisions de démo ne viennent d'aucun lieu réglé : un nom fixe, pour ne pas laisser croire le contraire.
    static let demoName = "Toulouse"

    /// Nom saisi dans les Réglages, sinon nom trouvé par géocodage inverse des coordonnées ; nil si aucun.
    static func label(placeName: String, mode: ServiceMode, geocoded: String?) -> String? {
        if mode == .demo { return demoName }
        if let name = placeName.nonEmptyTrimmed { return name }
        return geocoded?.nonEmptyTrimmed
    }

    /// Ce que le géocodage inverse rend de plus parlant : la commune, puis le quartier, puis la région.
    static func geocodedName(locality: String?, subLocality: String?, administrativeArea: String?) -> String? {
        let locality = locality?.nonEmptyTrimmed
        let sub = subLocality?.nonEmptyTrimmed
        if let locality, let sub, sub != locality { return "\(locality), \(sub)" }
        return locality ?? sub ?? administrativeArea?.nonEmptyTrimmed
    }
}
