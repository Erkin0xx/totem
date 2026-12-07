import Foundation

/// Contenu du QR code Wi-Fi lu par l'appareil photo de l'iPhone et d'Android :
/// `WIFI:T:WPA;S:<ssid>;P:<mot de passe>;;`.
enum WifiQRPayload {
    /// Barre oblique inverse, point-virgule, virgule, deux-points et guillemet sont précédés d'une
    /// barre oblique inverse. La barre d'abord, pour ne pas doubler celles qu'on ajoute.
    static func escape(_ text: String) -> String {
        var result = ""
        for character in text {
            if "\\;,:\"".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// Nil sans SSID. Sans mot de passe : réseau ouvert (`T:nopass`).
    static func make(ssid: String, password: String?) -> String? {
        guard !ssid.isEmpty else { return nil }
        guard let password, !password.isEmpty else {
            return "WIFI:T:nopass;S:\(escape(ssid));;"
        }
        return "WIFI:T:WPA;S:\(escape(ssid));P:\(escape(password));;"
    }
}
