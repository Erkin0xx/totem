import CryptoKit
import Foundation

/// Réponse de `POST /api` pendant l'appairage.
enum HuePairingResponse: Equatable, Sendable {
    case success(applicationKey: String, clientKey: String?)
    /// Erreur 101 : le bouton du pont n'a pas encore été pressé.
    case linkButtonNotPressed
    case failure(String)

    static func parse(_ data: Data) -> HuePairingResponse {
        guard let json = try? HueJSON.parse(data) else { return .failure("réponse inattendue") }
        let first = json.array?.first ?? json
        if let success = first["success"], let key = success["username"]?.string, !key.isEmpty {
            return .success(applicationKey: key, clientKey: success["clientkey"]?.string)
        }
        if let error = first["error"] {
            if error["type"]?.double == 101 { return .linkButtonNotPressed }
            return .failure(error["description"]?.string ?? "erreur inconnue")
        }
        return .failure("réponse inattendue")
    }

    static let requestBody: HueJSON = ["devicetype": "totem#ipad", "generateclientkey": true]
}

/// Enveloppe des réponses CLIP v2 : `{data: [...], errors: [{description}]}`.
enum HueEnvelope {
    static func data(_ json: HueJSON?) -> [HueJSON] {
        json?["data"]?.array ?? []
    }

    static func errors(_ json: HueJSON?) -> [String] {
        (json?["errors"]?.array ?? []).compactMap { $0["description"]?.string }
    }

    /// Descriptions jointes par « ; » et tronquées à 300 caractères.
    static func summary(_ descriptions: [String]) -> String {
        let joined = descriptions.joined(separator: "; ")
        return joined.count > 300 ? String(joined.prefix(300)) : joined
    }
}

/// Erreur d'une requête au pont.
enum HueRequestError: LocalizedError, Equatable {
    case status(Int, String)
    case unexpectedResponse

    var errorDescription: String? {
        switch self {
        case .status(let code, let detail): detail.isEmpty ? "Le pont Hue a répondu \(code)." : "Le pont Hue a répondu \(code) : \(detail)"
        case .unexpectedResponse: "Réponse inattendue du pont Hue."
        }
    }

    var isUnauthorized: Bool {
        if case .status(let code, _) = self { return code == 401 || code == 403 }
        return false
    }
}

/// Délai avant une nouvelle tentative de connexion au pont, selon le nombre d'échecs consécutifs.
enum HueBackoff {
    static let steps: [TimeInterval] = [1, 2, 5, 10, 30, 60]

    static func delay(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return steps[min(failures, steps.count) - 1]
    }
}

/// Épinglage du certificat du pont par confiance au premier usage.
///
/// Le pont présente un certificat que le système ne peut pas valider (autorité Signify privée ou
/// auto-signé, nom = identifiant du pont et non son adresse IP). On n'accepte donc pas la validation
/// système : l'empreinte SHA-256 du certificat feuille vue à l'appairage est enregistrée, puis toute
/// connexion qui présente une autre empreinte est refusée. « Réappairer » efface l'empreinte.
enum HuePinning {
    enum Decision: Equatable {
        case accept
        case reject
    }

    static func decide(presented: String?, pinned: String?) -> Decision {
        guard let presented, let pinned else { return .reject }
        return presented.lowercased() == pinned.lowercased() ? .accept : .reject
    }

    static func fingerprint(of certificateData: Data) -> String {
        SHA256.hash(data: certificateData).map { String(format: "%02x", $0) }.joined()
    }
}
