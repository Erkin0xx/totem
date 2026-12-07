import Foundation

/// URL et clé publishable : publiques par nature, donc hors trousseau.
/// La session de l'utilisateur est rangée dans le trousseau par supabase-swift.
struct SupabaseSettings: Codable, Equatable, Sendable {
    var projectURL: String = ""
    var publishableKey: String = ""
    var email: String = ""

    var isConfigured: Bool {
        URL(string: projectURL)?.host != nil && !publishableKey.isEmpty
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        projectURL = c.value(.projectURL, default: "")
        publishableKey = c.value(.publishableKey, default: "")
        email = c.value(.email, default: "")
    }
}

enum AuthState: Equatable, Sendable {
    case notConfigured
    case signedOut
    case signingIn
    case signedIn(email: String)
    case failed(String)
}
