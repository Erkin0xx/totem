import Foundation

/// État de présence tenu à partir des événements de `presence_events`.
///
/// Les événements peuvent arriver deux fois (Realtime puis resynchronisation) ou dans le
/// désordre (reconnexion) : un événement déjà vu ou plus ancien que le dernier connu ne change
/// rien. Une arrivée en étant déjà présent n'émet pas de transition.
struct PresenceTracker: Hashable, Sendable {
    private(set) var state: PresenceState = .unknown
    private(set) var lastEvent: PresenceEvent?
    private var seen: Set<UUID> = []

    init() {}

    /// État initial : celui du dernier événement connu, sans transition.
    init(history: [PresenceEvent]) {
        seen = Set(history.map(\.id))
        if let latest = history.max(by: { $0.createdAt < $1.createdAt }) {
            lastEvent = latest
            state = Self.state(after: latest.kind)
        }
    }

    mutating func apply(_ event: PresenceEvent) -> PresenceTransition? {
        guard seen.insert(event.id).inserted else { return nil }
        if let lastEvent, event.createdAt < lastEvent.createdAt { return nil }
        lastEvent = event
        let next = Self.state(after: event.kind)
        guard next != state else { return nil }
        let transition = PresenceTransition(from: state, to: next, event: event)
        state = next
        return transition
    }

    static func state(after kind: PresenceKind) -> PresenceState {
        kind == .arrive ? .present : .absent
    }
}

extension PresenceKind {
    var label: String {
        switch self {
        case .arrive: "Arrivée"
        case .leave: "Départ"
        }
    }
}

extension PresenceSource {
    var label: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .location: "Position"
        case .carplay: "CarPlay"
        }
    }
}
