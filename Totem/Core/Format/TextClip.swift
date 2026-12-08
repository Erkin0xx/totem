import Foundation

/// Coupes d'un texte long à une fin de mot, de la plus longue à la plus courte, pour qu'une vue garde
/// la première qui tient dans ses lignes au lieu de couper en plein mot.
enum TextClip {
    static let ellipsis = "\u{2026}"

    /// Le texte entier s'il ne dépasse pas `maxCharacters`, puis ses coupes à une fin de mot suivies de « … ».
    /// La ponctuation, les espaces et les retours à la ligne laissés en fin de coupe sont retirés ; le début reste.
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
            let head = trailingTrimmed(trimmed[..<end])
            guard !head.isEmpty, head.count < maxCharacters else { continue }
            let clip = head + ellipsis
            if clips.last != clip { clips.append(clip) }
        }
        return clips
    }

    private static func trailingTrimmed(_ text: Substring) -> String {
        let dropped = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        var end = text.endIndex
        while end > text.startIndex {
            let previous = text.index(before: end)
            guard text[previous].unicodeScalars.allSatisfy(dropped.contains) else { break }
            end = previous
        }
        return String(text[..<end])
    }
}
