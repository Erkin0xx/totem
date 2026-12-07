import Foundation

/// Codes météo WMO d'Open-Meteo.
enum WeatherCode {
    static func label(_ code: Int) -> String {
        switch code {
        case 0: "Dégagé"
        case 1: "Peu nuageux"
        case 2: "Nuageux"
        case 3: "Couvert"
        case 45: "Brouillard"
        case 48: "Brouillard givrant"
        case 51: "Bruine faible"
        case 53: "Bruine"
        case 55: "Bruine forte"
        case 56: "Bruine verglaçante"
        case 57: "Forte bruine verglaçante"
        case 61: "Pluie faible"
        case 63: "Pluie"
        case 65: "Pluie forte"
        case 66: "Pluie verglaçante"
        case 67: "Forte pluie verglaçante"
        case 71: "Neige faible"
        case 73: "Neige"
        case 75: "Neige forte"
        case 77: "Grains de neige"
        case 80: "Averses faibles"
        case 81: "Averses"
        case 82: "Averses violentes"
        case 85: "Averses de neige"
        case 86: "Fortes averses de neige"
        case 95: "Orage"
        case 96: "Orage avec grêle"
        case 97: "Orage fort"
        case 99: "Orage avec forte grêle"
        default: "Indéterminé"
        }
    }

    /// Symbole SF provisoire ; le lot Météo affine les variantes.
    static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "questionmark"
        }
    }
}
