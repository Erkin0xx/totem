import Foundation

/// Avant d'exécuter une commande de musique venue de Claude ou d'une automatisation : refuser ce qui ne fera
/// rien, pour que le statut renvoyé ne dise pas « Lecture lancée » alors que l'iPad reste muet.
enum MusicCommandRules {
    static func check(_ action: MusicAction, authorization: MusicAuthorization, hasQueue: Bool) throws {
        guard authorization == .authorized else { throw MusicError.notAuthorized }
        switch action {
        case .play, .next, .previous:
            guard hasQueue else { throw MusicError.nothingQueued }
        case .pause:
            break
        }
    }
}
