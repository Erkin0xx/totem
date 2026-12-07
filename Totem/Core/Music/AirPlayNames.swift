import Foundation

/// Noms des récepteurs AirPlay vus par Bonjour.
enum AirPlayNames {
    /// Nom affiché d'un service Bonjour. Les services `_raop._tcp` s'annoncent sous la forme
    /// `A1B2C3D4E5F6@Nom` (adresse MAC en hexadécimal, puis le nom) ; `_airplay._tcp` donne le nom seul.
    static func displayName(_ serviceName: String) -> String {
        if let at = serviceName.firstIndex(of: "@") {
            let prefix = serviceName[..<at]
            if !prefix.isEmpty, prefix.allSatisfy(\.isHexDigit) {
                return String(serviceName[serviceName.index(after: at)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return serviceName.trimmingCharacters(in: .whitespaces)
    }

    /// Vrai si le service annonce le Mac réglé, sans tenir compte de la casse ni des accents.
    static func matches(_ serviceName: String, receiverName: String) -> Bool {
        let wanted = key(receiverName)
        guard !wanted.isEmpty else { return false }
        return key(displayName(serviceName)) == wanted
    }

    /// Clé de comparaison : `matchKey`, apostrophes typographiques ramenées à l'apostrophe droite
    /// (macOS nomme les Mac « MacBook d’Erki », le clavier tape souvent « d'Erki »).
    static func key(_ name: String) -> String {
        name.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{02BC}", with: "'")
            .matchKey
    }

    /// Noms affichés, sans doublon (un Mac s'annonce en `_airplay` et en `_raop`), triés.
    static func receivers(from serviceNames: some Sequence<String>) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for name in serviceNames {
            let display = displayName(name)
            guard !display.isEmpty, seen.insert(key(display)).inserted else { continue }
            result.append(display)
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func isVisible(_ receiverName: String, among serviceNames: some Sequence<String>) -> Bool {
        serviceNames.contains { matches($0, receiverName: receiverName) }
    }
}
