import CoreGraphics

/// Format de l'agenda sur l'accueil (Réglages, Agenda et travail) : la journée dans une carte de la colonne
/// principale, ou la semaine en bande dans la rangée 2, à gauche de la musique.
enum HomeAgendaFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case day, week

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: "Journée"
        case .week: "Semaine"
        }
    }
}

/// Gabarit de l'accueil en verre noir (décision 029) : sous l'en-tête, deux rangées.
///
/// - Rangée 1 : les lampes dans l'emplacement large (`1.35fr`), puis deux colonnes (`1fr`) où coulent les cartes.
///   Elle prend la hauteur de son contenu le plus haut (lampes à leur hauteur, cartes empilées), au plus la moitié
///   de la zone : les lampes ne sont jamais étirées en demi-colonne, et la rangée 2 reçoit ce qui reste.
/// - Rangée 2, format Journée : trois colonnes égales, la première pour les messages et l'agenda du jour (colonne
///   principale), les deux autres pour les cartes qui coulent.
/// - Rangée 2, format Semaine : la bande des jours (cinq visibles, qui défilent), puis la musique à droite, alignée
///   sur la dernière colonne occupée de la rangée 1. Les messages passent alors dans les colonnes de la rangée 1, avant les
///   autres cartes. Si la musique ne tient pas à la hauteur de la rangée, elle est repliée et la bande prend toute
///   la largeur.
///
/// Le format Semaine n'est gardé que s'il laisse à la bande `weekMinimumHeight` et ne replie aucune carte
/// prioritaire (messages, carte datée du jour) : sinon l'accueil repasse seul au format Journée (`keepsWeek`).
///
/// Chaque carte va dans la première colonne où elle tient ; les cartes datées du jour (anniversaire ou date
/// importante du jour) sont placées avant les autres. Dans une colonne, l'ordre de `HomeLayoutRules` est gardé, et
/// les cartes sont étirées pour la remplir. Sont repliées, jamais coupées, et restent accessibles depuis la pastille
/// « N de plus » de l'en-tête :
/// - ce qui ne tient nulle part ;
/// - au-delà de `maxCards` cartes à l'écran (spécification, densité), les dernières qui coulent, même si elles
///   tiendraient ;
/// - dans la rangée 2, une carte qui reste seule dans sa colonne sans en remplir `loneCardMinimumFill` : étirée,
///   elle montrerait un grand vide. Sauf si elle est datée du jour. Les cartes suivantes peuvent alors prendre sa
///   place. La rangée 1, resserrée sur son contenu, n'a pas ce problème.
/// Une colonne vide cède sa largeur, une rangée vide sa hauteur.
enum HomeGridFit {
    /// Cartes posées sur l'accueil au plus, en-tête non compris.
    static let maxCards = 7

    /// Cartes d'une colonne, dans l'ordre, avec leur hauteur finale et leur position depuis le haut de la colonne.
    struct Slot: Equatable, Sendable {
        var item: Int
        var y: CGFloat
        var height: CGFloat
    }

    /// Résultat du placement : les colonnes et les cartes repliées (non vides), dans l'ordre.
    struct Fit: Equatable, Sendable {
        var columns: [[Slot]]
        var folded: [Int]
        /// Hauteur occupée par les cartes de chaque colonne avant l'étirement, espacements compris.
        var used: [CGFloat] = []
    }

    /// Hauteur minimale d'une carte souple ; en dessous, elle est repliée.
    static let flexibleMinimum: CGFloat = 140
    /// Une carte vide (rien à rappeler) mesure zéro et ne prend pas d'espacement.
    static let emptyThreshold: CGFloat = 0.5

    /// `ideals[i][c]` : hauteur idéale de la carte i dans la colonne c ; nil pour une carte souple (elle prend
    /// le reste, au moins `flexibleMinimum`) ; 0 pour une carte sans objet (masquée, ni placée ni repliée).
    /// `priority[i]` : carte datée du jour, placée avant les autres. `heights[c]` : hauteur de la colonne c.
    /// `limit` : cartes posées au plus ; les suivantes qui ont un objet sont repliées.
    static func fit(ideals: [[CGFloat?]], priority: [Bool] = [], heights: [CGFloat], spacing: CGFloat,
                    limit: Int = .max) -> Fit {
        let columnCount = heights.count
        var members = [[(item: Int, need: CGFloat, flexible: Bool)]](repeating: [], count: columnCount)
        var used = [CGFloat](repeating: 0, count: columnCount)
        var folded: [Int] = []
        var placedCount = 0
        let isPriority = { (item: Int) in priority.indices.contains(item) && priority[item] }
        let order = ideals.indices.filter(isPriority) + ideals.indices.filter { !isPriority($0) }
        items: for item in order {
            let row = ideals[item]
            var hasContent = false
            for column in 0..<columnCount {
                let ideal = row.indices.contains(column) ? row[column] : row.last ?? 0
                let need = ideal ?? flexibleMinimum
                guard need > emptyThreshold else { continue }
                hasContent = true
                guard placedCount < limit else { break }
                let gap: CGFloat = members[column].isEmpty ? 0 : spacing
                if used[column] + gap + need <= heights[column] + emptyThreshold {
                    members[column].append((item, need, ideal == nil))
                    used[column] += gap + need
                    placedCount += 1
                    continue items
                }
            }
            if hasContent { folded.append(item) }
        }
        let columns = members.enumerated().map { column, cards in
            stretch(cards.sorted { $0.item < $1.item }, height: heights[column], spacing: spacing)
        }
        return Fit(columns: columns, folded: folded.sorted(), used: used)
    }

    /// Part de sa colonne qu'une carte seule doit remplir d'elle-même pour ne pas être repliée.
    static let loneCardMinimumFill: CGFloat = 0.6

    /// `fit`, puis replie les cartes seules dans leur colonne qui n'en remplissent pas `loneCardMinimumFill`
    /// (hors cartes datées du jour et cartes souples), et recommence sans elles : la place et le budget libérés
    /// peuvent servir aux cartes suivantes. S'arrête quand plus aucune carte n'est repliée ainsi.
    /// `loneColumns` : colonnes où la règle s'applique ; nil, toutes.
    static func fitWithoutLoneHalfCards(ideals: [[CGFloat?]], priority: [Bool] = [], heights: [CGFloat],
                                        spacing: CGFloat, limit: Int = .max, loneColumns: Set<Int>? = nil) -> Fit {
        let isPriority = { (item: Int) in priority.indices.contains(item) && priority[item] }
        var dropped = Set<Int>()
        while true {
            let kept = ideals.indices.map { dropped.contains($0) ? ideals[$0].map { _ -> CGFloat? in 0 } : ideals[$0] }
            let result = fit(ideals: kept, priority: priority, heights: heights, spacing: spacing, limit: limit)
            let lone = result.columns.indices.compactMap { column -> Int? in
                guard loneColumns?.contains(column) ?? true, result.columns[column].count == 1, let item = result.columns[column].first?.item,
                      !isPriority(item) else { return nil }
                let row = ideals[item]
                guard let ideal = row.indices.contains(column) ? row[column] : row.last ?? 0 else { return nil }
                return ideal < heights[column] * loneCardMinimumFill ? item : nil
            }
            guard !lone.isEmpty else {
                return Fit(columns: result.columns, folded: Array(Set(result.folded).union(dropped)).sorted(),
                           used: result.used)
            }
            dropped.formUnion(lone)
        }
    }

    /// Colonnes de même hauteur, sans priorité.
    static func columns(ideals: [[CGFloat?]], columnCount: Int, height: CGFloat, spacing: CGFloat) -> [[Slot]] {
        fit(ideals: ideals, heights: Array(repeating: height, count: columnCount), spacing: spacing).columns
    }

    /// Étire les cartes d'une colonne pour qu'elle soit pleine : le reste va aux cartes souples, sinon à parts égales.
    static func stretch(_ members: [(item: Int, need: CGFloat, flexible: Bool)], height: CGFloat,
                        spacing: CGFloat) -> [Slot] {
        guard !members.isEmpty else { return [] }
        let used = members.reduce(0) { $0 + $1.need } + spacing * CGFloat(members.count - 1)
        let extra = max(0, height - used)
        let flexibleCount = members.filter(\.flexible).count
        var y: CGFloat = 0
        return members.map { member in
            let share = flexibleCount > 0 ? (member.flexible ? extra / CGFloat(flexibleCount) : 0)
                                          : extra / CGFloat(members.count)
            let slot = Slot(item: member.item, y: y, height: member.need + share)
            y += slot.height + spacing
            return slot
        }
    }

    /// Vrai si chaque colonne occupée (largeur réelle non nulle) est posée à la largeur où ses cartes ont été mesurées.
    static func isMeasuredAtActualWidths(measured: [CGFloat], actual: [CGFloat]) -> Bool {
        zip(measured, actual).allSatisfy { measured, actual in actual == 0 || abs(measured - actual) < 0.5 }
    }

    /// Largeurs de la seconde mesure : la largeur réelle des colonnes occupées, la première mesure pour les autres.
    static func remeasureWidths(measured: [CGFloat], actual: [CGFloat]) -> [CGFloat] {
        zip(measured, actual).map { measured, actual in actual > 0 ? actual : measured }
    }

    /// Largeurs des colonnes d'une rangée selon leurs parts ; une colonne inutilisée vaut 0 et cède sa place.
    static func widths(total: CGFloat, fractions: [CGFloat], used: [Bool], spacing: CGFloat) -> [CGFloat] {
        let shown = zip(fractions, used).filter(\.1).map(\.0)
        guard !shown.isEmpty else { return fractions.map { _ in 0 } }
        let available = total - spacing * CGFloat(shown.count - 1)
        let sum = shown.reduce(0, +)
        return zip(fractions, used).map { fraction, isUsed in
            guard isUsed else { return 0 }
            return shown.count == 1 ? available : available * fraction / sum
        }
    }

    // MARK: Gabarit complet

    /// Zone de contenu de l'accueil sur l'iPad 1024 x 768 : 20 pt de marge partout, toute la largeur. Le dock se
    /// pose par-dessus quand il est montré et ne réserve rien (décision 028).
    static let referenceSize = CGSize(width: 984, height: 728)
    /// Parts de la rangée 1 : lampes, puis deux colonnes de cartes.
    static let firstRowFractions: [CGFloat] = [1.35, 1, 1]
    /// Parts de la rangée 2 au format Journée : colonne principale, puis deux colonnes de cartes.
    static let secondRowFractions: [CGFloat] = [1, 1, 1]
    /// Hauteur sous laquelle la bande de la semaine ne montre plus deux rendez-vous par jour : format Journée.
    static let weekMinimumHeight: CGFloat = 272

    /// Rôle d'une carte dans le gabarit.
    enum Role: Sendable {
        /// Emplacement large de la rangée 1 (les lampes).
        case wide
        /// Colonne principale de la rangée 2 (messages, agenda du jour).
        case main
        /// Cartes qui coulent dans les colonnes libres.
        case flow
        /// Bande de la semaine, rangée 2, à gauche de la musique.
        case week
        /// Musique : à droite de la bande en format Semaine ; en format Journée, une carte qui coule comme les autres.
        case music
    }

    struct Item: Equatable, Sendable {
        var role: Role
        /// Carte souple : prend le reste de sa colonne (l'agenda du jour).
        var isFlexible = false
        /// Carte datée du jour : placée avant les autres, et jamais repliée par le format Semaine.
        var isPriority = false
        /// Pour la musique : coule avec les autres cartes en format Journée. Faux quand l'accueil de ce moment ne la
        /// montre que pour accompagner la bande (la nuit) : elle est alors écartée en format Journée.
        var showsInDayFormat = true
    }

    /// Placement complet : cadres depuis le haut à gauche de la zone des rangées, sous l'en-tête.
    struct Layout: Equatable, Sendable {
        var format: HomeAgendaFormat
        var frames: [Int: CGRect]
        /// Cartes qui ont un objet mais ne tiennent pas : derrière la pastille « N de plus ».
        var folded: [Int]
        /// Variante d'agenda que le format retenu n'affiche pas (ni posée, ni repliée).
        var unused: [Int]
        var firstRowHeight: CGFloat
        var secondRowHeight: CGFloat
        /// Largeurs de mesure : lampes, colonnes 1 et 2 de la rangée 1, colonne principale (ou bande), colonnes 2 et 3
        /// de la rangée 2 (en format Semaine : la musique, puis rien).
        var measured: [CGFloat]
        /// Largeur d'une colonne de la rangée 2 quand les trois sont occupées (pose des cartes repliées).
        var nominalColumnWidth: CGFloat
    }

    /// Garde le format Semaine si la bande garde sa hauteur minimale et qu'aucune carte prioritaire n'est repliée.
    static func keepsWeek(weekHeight: CGFloat, foldsPriorityCard: Bool) -> Bool {
        weekHeight >= weekMinimumHeight && !foldsPriorityCard
    }

    /// Place les cartes de l'accueil. `ideal(carte, largeur)` rend sa hauteur idéale à cette largeur : nil pour une
    /// carte souple, 0 pour une carte sans objet, l'infini pour une carte plus large que la colonne.
    ///
    /// Le format Semaine est essayé d'abord s'il est demandé et qu'une bande est fournie ; sinon, ou s'il ne tient
    /// pas (`keepsWeek`), le format Journée. Première mesure aux largeurs les plus étroites ; si une colonne vide a
    /// cédé sa largeur, le placement est refait aux largeurs réelles et gardé s'il occupe les mêmes colonnes.
    static func layout(items: [Item], width: CGFloat, height: CGFloat, spacing: CGFloat,
                       preferred: HomeAgendaFormat, maxCards: Int = HomeGridFit.maxCards,
                       ideal: (Int, CGFloat) -> CGFloat?) -> Layout {
        if preferred == .week, items.contains(where: { $0.role == .week }) {
            let week = remeasured(.week, items: items, width: width, height: height, spacing: spacing,
                                  maxCards: maxCards, ideal: ideal)
            if keepsWeek(weekHeight: week.layout.secondRowHeight, foldsPriorityCard: week.foldsPriority) {
                return week.layout
            }
        }
        return remeasured(.day, items: items, width: width, height: height, spacing: spacing, maxCards: maxCards,
                          ideal: ideal).layout
    }

    private struct Attempt {
        var layout: Layout
        var actual: [CGFloat]
        var foldsPriority: Bool
    }

    private static func remeasured(_ format: HomeAgendaFormat, items: [Item], width: CGFloat, height: CGFloat,
                                   spacing: CGFloat, maxCards: Int, ideal: (Int, CGFloat) -> CGFloat?) -> Attempt {
        let first = widths(total: width, fractions: firstRowFractions, used: [true, true, true], spacing: spacing)
        let second = widths(total: width, fractions: secondRowFractions, used: [true, true, true], spacing: spacing)
        // En format Semaine, la musique prend la largeur de la dernière colonne de la rangée 1 et s'aligne sur elle.
        let nominal = format == .week ? first + [max(0, width - first[2] - spacing), first[2], 0] : first + second
        func attempt(_ measured: [CGFloat]) -> Attempt {
            place(format, measured: measured, items: items, width: width, height: height, spacing: spacing,
                  maxCards: maxCards, columnWidth: second[0], ideal: ideal)
        }
        let initial = attempt(nominal)
        guard !isMeasuredAtActualWidths(measured: nominal, actual: initial.actual) else { return initial }
        let again = attempt(remeasureWidths(measured: nominal, actual: initial.actual))
        return isMeasuredAtActualWidths(measured: again.layout.measured, actual: again.actual) ? again : initial
    }

    private static func place(_ format: HomeAgendaFormat, measured: [CGFloat], items: [Item], width: CGFloat,
                              height: CGFloat, spacing: CGFloat, maxCards: Int, columnWidth: CGFloat,
                              ideal: (Int, CGFloat) -> CGFloat?) -> Attempt {
        let equalRow = max(0, (height - spacing) / 2)
        let indices = items.indices
        let wide = indices.first { items[$0].role == .wide && (ideal($0, measured[0]) ?? 1) > emptyThreshold }
        let wideIdeal = wide.map { min(ideal($0, measured[0]) ?? equalRow, equalRow) }
        let week = format == .week ? indices.first { items[$0].role == .week } : nil
        let music = format == .week ? indices.first { items[$0].role == .music } : nil
        let musicIdeal = music.map { ideal($0, measured[4]) ?? flexibleMinimum } ?? 0
        let musicCounts = musicIdeal > emptyThreshold
        let mainItems: [Int]
        var flowItems = indices.filter {
            items[$0].role == .flow || (format == .day && items[$0].role == .music && items[$0].showsInDayFormat)
        }
        var flowPriority = flowItems.map { items[$0].isPriority }
        var unused = indices.filter {
            (items[$0].role == .week && $0 != week) || (items[$0].role == .music && $0 != music && !flowItems.contains($0))
        }
        switch format {
        case .day:
            mainItems = indices.filter { items[$0].role == .main }
        case .week:
            // Les messages rejoignent les cartes qui coulent, en tête ; l'agenda du jour cède sa place à la bande.
            let moved = indices.filter { items[$0].role == .main && !items[$0].isFlexible }
            unused += indices.filter { items[$0].role == .main && items[$0].isFlexible }
            mainItems = []
            flowItems = moved + flowItems
            flowPriority = moved.map { _ in true } + flowPriority
        }
        let flowWidths = format == .day ? [measured[1], measured[2], measured[4], measured[5]]
                                        : [measured[1], measured[2]]
        let flowIdeals = flowItems.map { item in flowWidths.map { ideal(item, $0) } }
        let mainIdeals = mainItems.map { [ideal($0, measured[3])] }

        func fits(first: CGFloat, second: CGFloat) -> (main: Fit, flow: Fit) {
            let main = fit(ideals: mainIdeals, heights: [second], spacing: spacing)
            let placedMain = main.columns.joined().count
            let budget = max(0, maxCards - (wide == nil ? 0 : 1) - (week == nil ? 0 : 1) - (musicCounts ? 1 : 0)
                                - placedMain)
            let heights = format == .day ? [first, first, second, second] : [first, first]
            // La rangée 1 se resserre sur son contenu : une carte seule y est étirée au plus à la hauteur de sa
            // voisine la plus haute, jamais à une demi-hauteur d'écran. La règle des cartes seules n'y vaut pas.
            let flow = fitWithoutLoneHalfCards(ideals: flowIdeals, priority: flowPriority, heights: heights,
                                               spacing: spacing, limit: budget, loneColumns: [2, 3])
            return (main, flow)
        }

        // Premier passage à rangées égales, puis la rangée 1 se resserre sur son contenu et cède le reste.
        let even = fits(first: equalRow, second: equalRow)
        let firstUsed = max(wideIdeal ?? 0, even.flow.used[0], even.flow.used[1])
        let hasFirst = wide != nil || !even.flow.columns[0].isEmpty || !even.flow.columns[1].isEmpty
        let firstHeight = hasFirst ? min(equalRow, firstUsed) : 0
        let secondHeight = max(0, height - (hasFirst ? firstHeight + spacing : 0))
        let final = firstHeight == equalRow && secondHeight == equalRow
            ? even : fits(first: firstHeight, second: secondHeight)
        let main = final.main, flow = final.flow
        let showsMusic = week != nil && musicCounts && musicIdeal <= secondHeight + emptyThreshold

        let secondTop = hasFirst ? firstHeight + spacing : 0
        let firstWidths = widths(total: width, fractions: firstRowFractions,
                                 used: [wide != nil, !flow.columns[0].isEmpty, !flow.columns[1].isEmpty],
                                 spacing: spacing)
        // La musique prend la largeur de la dernière colonne occupée de la rangée 1 et s'aligne sur elle (la nuit, la
        // rangée 1 n'a que les lampes et une colonne, en parts 1,35 et 1). Sans deux colonnes occupées, rien à quoi
        // s'aligner : la largeur nominale d'une colonne.
        let musicWidth = firstWidths.filter { $0 > 0 }.count >= 2
            ? (firstWidths[2] > 0 ? firstWidths[2] : firstWidths[1]) : measured[4]
        let secondWidths: [CGFloat] = switch format {
        case .day:
            widths(total: width, fractions: secondRowFractions,
                   used: [!main.columns[0].isEmpty, !flow.columns[2].isEmpty, !flow.columns[3].isEmpty],
                   spacing: spacing)
        case .week:
            showsMusic ? [width - musicWidth - spacing, musicWidth, 0] : [week == nil ? 0 : width, 0, 0]
        }

        var frames: [Int: CGRect] = [:]
        func put(_ slots: [Slot], from list: [Int], x: CGFloat, top: CGFloat, width: CGFloat) {
            for slot in slots {
                frames[list[slot.item]] = CGRect(x: x, y: top + slot.y, width: width, height: slot.height)
            }
        }
        var x: CGFloat = 0
        if let wide {
            frames[wide] = CGRect(x: 0, y: 0, width: firstWidths[0], height: firstHeight)
            x += firstWidths[0] + spacing
        }
        for column in 0..<2 where firstWidths[column + 1] > 0 {
            put(flow.columns[column], from: flowItems, x: x, top: 0, width: firstWidths[column + 1])
            x += firstWidths[column + 1] + spacing
        }
        x = 0
        if let week {
            frames[week] = CGRect(x: 0, y: secondTop, width: secondWidths[0], height: secondHeight)
            if showsMusic, let music {
                frames[music] = CGRect(x: width - secondWidths[1], y: secondTop, width: secondWidths[1],
                                       height: secondHeight)
            }
        } else {
            let secondColumns = [main.columns[0], flow.columns.count > 2 ? flow.columns[2] : [],
                                 flow.columns.count > 3 ? flow.columns[3] : []]
            for (column, slots) in secondColumns.enumerated() where secondWidths[column] > 0 {
                put(slots, from: column == 0 ? mainItems : flowItems, x: x, top: secondTop,
                    width: secondWidths[column])
                x += secondWidths[column] + spacing
            }
        }

        let foldedMusic = music.map { musicCounts && !showsMusic ? [$0] : [] } ?? []
        let folded = (main.folded.map { mainItems[$0] } + flow.folded.map { flowItems[$0] } + foldedMusic).sorted()
        let foldsPriority = flow.folded.contains { flowPriority[$0] }
            || main.folded.contains { items[mainItems[$0]].isPriority }
        let layout = Layout(format: format, frames: frames, folded: folded, unused: unused.sorted(),
                            firstRowHeight: firstHeight, secondRowHeight: secondHeight, measured: measured,
                            nominalColumnWidth: columnWidth)
        return Attempt(layout: layout, actual: firstWidths + secondWidths, foldsPriority: foldsPriority)
    }
}
