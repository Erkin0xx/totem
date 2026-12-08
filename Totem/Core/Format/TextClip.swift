import Foundation

/// Coupes d'un texte long à une fin de mot, de la plus longue à la plus courte, pour qu'une vue garde
/// la première qui tient dans ses lignes au lieu de couper en plein mot.
enum TextClip {
    static let ellipsis = "\u{2026}"

    /// Le texte entier s'il ne dépasse pas `maxCharacters`, puis ses coupes à une fin de mot suivies de « … ».
    /// La ponctuation et les espaces laissés en fin de coupe sont retirés.
    static func wordClips(_ text: String, maxCharacters: Int = 160) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var clips: [String] = trimmed.count <= maxCharacters ? [trimmed] : []
        var ends: [String.Index] = []
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            if trimmed[index].isWhitespace { ends.append(index) }
            index = trimmed.index(after: index)
        }
        for end in ends.reversed() {
            let head = trimmed[..<end].trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
            guard !head.isEmpty, head.count < maxCharacters else { continue }
            let clip = head + ellipsis
            if clips.last != clip { clips.append(clip) }
        }
        return clips
    }
}
