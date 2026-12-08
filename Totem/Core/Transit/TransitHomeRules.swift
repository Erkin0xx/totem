import Foundation

/// Carte Métro de l'accueil : textes qui tiennent sur une ligne, sans coupure au milieu d'un mot.
///
/// La vue essaie les variantes dans l'ordre (`ViewThatFits`) et garde la première qui tient : le texte entier
/// d'abord, puis des versions abrégées, puis coupées après un mot entier, jamais après un mot vide (« de »,
/// « et »...). Le texte entier se lit sur la page Trajets.
enum TransitHomeRules {
    /// Délai avant un passage : « imminent », un nombre de minutes, ou l'heure au-delà d'une heure.
    enum Countdown: Equatable, Sendable {
        case imminent
        case minutes(Int)
        case at(Date)
    }

    static func countdown(_ date: Date, now: Date) -> Countdown {
        if date.timeIntervalSince(now) < 60 { return .imminent }
        let minutes = TransitRules.minutesUntil(date, now: now)
        return minutes >= 60 ? .at(date) : .minutes(minutes)
    }

    /// Abréviations usuelles des noms d'arrêt (mots entiers, accents compris).
    static let abbreviations: [String: String] = [
        "Université": "Univ.", "Saint": "St", "Sainte": "Ste", "Avenue": "Av.", "Boulevard": "Bd",
        "Place": "Pl.", "Hôpital": "Hôp.", "Centre": "Ctre", "Collège": "Coll.", "Lycée": "Lyc.",
    ]

    static let shortForms = Set(abbreviations.values)

    /// Mots après lesquels une coupure ne veut rien dire.
    static let stopWords: Set<String> = [
        ":", "-", "à", "au", "aux", "de", "des", "du", "d'", "en", "entre", "et", "la", "le", "les", "l'", "ou",
        "par", "pour", "sur", "vers",
    ]

    /// Destination : nom entier, nom abrégé, puis coupé après un mot (« Balma… » pour « Balma-Gramont »).
    static func nameCandidates(_ name: String) -> [String] {
        let full = name.trimmingCharacters(in: .whitespaces)
        guard !full.isEmpty else { return [full] }
        let short = abbreviate(full)
        var candidates = [full]
        if short != full { candidates.append(short) }
        candidates += wordPrefixes(short, minimumWords: 1)
        return unique(candidates)
    }

    /// Titre de perturbation : entier, puis coupé après un mot, sans jamais perdre la ligne (« Tram T1 : »).
    static func disruptionCandidates(_ title: String) -> [String] {
        let full = title.trimmingCharacters(in: .whitespaces)
        let words = full.split(separator: " ")
        // Préfixe « Tram T1 : » ou « Tram T1: » : on garde au moins un mot après lui.
        let prefixWords = words.firstIndex { $0.hasSuffix(":") }.map { $0 + 1 } ?? 0
        return unique([full] + wordPrefixes(full, minimumWords: prefixWords + 1))
    }

    /// Le texte coupé après 1, 2, ... mots, du plus long au plus court, suivi de « … ». Un nom d'un seul mot
    /// composé (« Balma-Gramont ») se coupe à ses traits d'union.
    static func wordPrefixes(_ text: String, minimumWords: Int) -> [String] {
        var separator = " "
        var words = text.split(separator: " ").map(String.init)
        if words.count == 1 {
            separator = "-"
            words = text.split(separator: "-").map(String.init)
        }
        guard words.count > max(1, minimumWords) else { return [] }
        return stride(from: words.count - 1, through: max(1, minimumWords), by: -1).compactMap { count in
            // Jamais juste après un mot vide, une abréviation (« Univ. », « St », « Bd ») ou un deux-points.
            let last = words[count - 1]
            guard !stopWords.contains(last.lowercased()), !shortForms.contains(last),
                  !last.hasSuffix("."), !last.hasSuffix("'"), !last.hasSuffix(":") else {
                return nil
            }
            return words.prefix(count).joined(separator: separator) + "…"
        }
    }

    static func abbreviate(_ name: String) -> String {
        name.split(separator: " ", omittingEmptySubsequences: false).map { word in
            word.split(separator: "-", omittingEmptySubsequences: false)
                .map { abbreviations[String($0)] ?? String($0) }
                .joined(separator: "-")
        }
        .joined(separator: " ")
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
