import Foundation

/// Playlists favorites : l'ordre choisi dans les Réglages fait foi.
enum FavoritePlaylists {
    /// Favorites connues, dans l'ordre réglé. Un identifiant absent de la bibliothèque est ignoré.
    static func ordered(_ all: [Playlist], favoriteIds: [String]) -> [Playlist] {
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return favoriteIds.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return byId[id]
        }
    }

    /// Affiches de la page Musique : les favorites, ou toute la bibliothèque si aucune n'est choisie.
    static func displayed(_ all: [Playlist], favoriteIds: [String]) -> [Playlist] {
        let favorites = ordered(all, favoriteIds: favoriteIds)
        return favorites.isEmpty ? all : favorites
    }

    static func toggled(_ favoriteIds: [String], id: String) -> [String] {
        favoriteIds.contains(id) ? favoriteIds.filter { $0 != id } : favoriteIds + [id]
    }

    /// Déplace parmi les favorites visibles ; celles absentes de la bibliothèque restent, en fin de liste.
    static func moved(_ favoriteIds: [String], visibleIds: [String], from source: IndexSet, to destination: Int) -> [String] {
        var visible = visibleIds
        let moving = source.sorted().map { visible[$0] }
        let insertAt = destination - source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { visible.remove(at: index) }
        visible.insert(contentsOf: moving, at: min(max(0, insertAt), visible.count))
        let hidden = favoriteIds.filter { !visibleIds.contains($0) }
        return visible + hidden
    }
}
