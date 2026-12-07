import Foundation

/// Champs utiles de `embedded.mobileprovision`.
struct ProvisioningProfile: Equatable, Sendable {
    var name: String?
    var teamName: String?
    var applicationIdentifier: String?
    var creationDate: Date?
    var expirationDate: Date
    var provisionedDeviceCount: Int

    /// Le fichier est une enveloppe CMS (PKCS#7) signée autour d'un plist XML. iOS n'offre pas
    /// `CMSDecoder` : on découpe le plist dans les octets, sans vérifier la signature (iOS l'a déjà
    /// vérifiée pour lancer l'app). Données absentes, tronquées ou sans date d'expiration : nil.
    static func parse(_ data: Data) -> ProvisioningProfile? {
        guard let plist = extractPlist(from: data),
              let object = try? PropertyListSerialization.propertyList(from: plist, format: nil),
              let dictionary = object as? [String: Any],
              let expiration = dictionary["ExpirationDate"] as? Date else {
            return nil
        }
        let entitlements = dictionary["Entitlements"] as? [String: Any]
        return ProvisioningProfile(
            name: dictionary["Name"] as? String,
            teamName: dictionary["TeamName"] as? String,
            applicationIdentifier: entitlements?["application-identifier"] as? String,
            creationDate: dictionary["CreationDate"] as? Date,
            expirationDate: expiration,
            provisionedDeviceCount: (dictionary["ProvisionedDevices"] as? [Any])?.count ?? 0
        )
    }

    static func extractPlist(from data: Data) -> Data? {
        let start = Data("<?xml".utf8)
        let end = Data("</plist>".utf8)
        guard let head = data.range(of: start),
              let tail = data.range(of: end, in: head.upperBound..<data.endIndex) else {
            return nil
        }
        return data.subdata(in: head.lowerBound..<tail.upperBound)
    }
}
