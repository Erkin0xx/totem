import Foundation

/// Réseau de démonstration : quelques arrêts toulousains, passages cadencés recalculés à chaque
/// appel autour de l'heure courante. Identifiants préfixés pour ne jamais partir vers Tisséo.
enum DemoTransitData {
    static let idPrefix = "stop_area:demo-"

    static let lineA = TransitLine(id: "line:demo-a", shortName: "A", name: "Basso Cambo / Balma-Gramont",
                                   backgroundHex: "#E2001A", foregroundHex: "#FFFFFF")
    static let lineB = TransitLine(id: "line:demo-b", shortName: "B", name: "Borderouge / Ramonville",
                                   backgroundHex: "#FFCD00", foregroundHex: "#000000")
    static let lineT1 = TransitLine(id: "line:demo-t1", shortName: "T1", name: "Aéroconstellation / Palais de Justice",
                                    backgroundHex: "#00A88F", foregroundHex: "#FFFFFF")

    private struct Service {
        var line: TransitLine
        var destination: String
        /// Intervalle entre deux passages, en secondes.
        var headway: Int
        var phase: Int
        var isRealTime: Bool
    }

    private static let network: [(stop: TransitStop, services: [Service])] = [
        (TransitStop(id: idPrefix + "arenes", name: "Arènes", cityName: "TOULOUSE"), [
            Service(line: lineA, destination: "Balma-Gramont", headway: 240, phase: 70, isRealTime: false),
            Service(line: lineA, destination: "Basso Cambo", headway: 240, phase: 190, isRealTime: false),
            Service(line: lineT1, destination: "Palais de Justice", headway: 540, phase: 300, isRealTime: true),
        ]),
        (TransitStop(id: idPrefix + "jean-jaures", name: "Jean Jaurès", cityName: "TOULOUSE"), [
            Service(line: lineA, destination: "Balma-Gramont", headway: 240, phase: 20, isRealTime: false),
            Service(line: lineA, destination: "Basso Cambo", headway: 240, phase: 140, isRealTime: false),
            Service(line: lineB, destination: "Borderouge", headway: 210, phase: 50, isRealTime: false),
            Service(line: lineB, destination: "Ramonville", headway: 210, phase: 160, isRealTime: false),
        ]),
        (TransitStop(id: idPrefix + "capitole", name: "Capitole", cityName: "TOULOUSE"), [
            Service(line: lineA, destination: "Balma-Gramont", headway: 240, phase: 0, isRealTime: false),
            Service(line: lineA, destination: "Basso Cambo", headway: 240, phase: 120, isRealTime: false),
        ]),
        (TransitStop(id: idPrefix + "francois-verdier", name: "François Verdier", cityName: "TOULOUSE"), [
            Service(line: lineB, destination: "Borderouge", headway: 210, phase: 30, isRealTime: false),
            Service(line: lineB, destination: "Ramonville", headway: 210, phase: 130, isRealTime: false),
        ]),
    ]

    static var stops: [TransitStop] { network.map(\.stop) }

    /// Arènes, ligne A vers Balma-Gramont et Basso Cambo, et le tram T1.
    static var defaultChoices: [TransitStopChoice] { [TransitStopChoice(stop: network[0].stop)] }

    static func search(_ term: String) -> [TransitStop] {
        let needle = term.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        return stops.filter {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
                .contains(needle)
        }
    }

    static func departures(at stops: [TransitStopChoice], now: Date, time: TimeContext, perRoute: Int = 3) -> [TransitDeparture] {
        let midnight = time.startOfDay(now)
        let elapsed = Int(now.timeIntervalSince(midnight))
        var result: [TransitDeparture] = []
        for choice in stops {
            guard let entry = network.first(where: { $0.stop.id == choice.stop.id }) else { continue }
            for service in entry.services {
                // Premier passage qui n'est pas encore parti, puis les suivants.
                var slot = (elapsed - service.phase) / service.headway + 1
                if (elapsed - service.phase) < 0 { slot = 0 }
                for index in 0..<perRoute {
                    let seconds = service.phase + (slot + index) * service.headway
                    // Le tram, en temps réel, glisse de quelques secondes d'un passage à l'autre.
                    let drift = service.isRealTime ? ((slot + index) % 3) * 40 : 0
                    result.append(TransitDeparture(
                        stopId: entry.stop.id,
                        stopName: entry.stop.name,
                        line: service.line,
                        destinationId: idPrefix + "dest-" + service.destination.lowercased(),
                        destinationName: service.destination,
                        date: midnight.addingTimeInterval(TimeInterval(seconds + drift)),
                        isRealTime: service.isRealTime
                    ))
                }
            }
        }
        return result.sorted { $0.date < $1.date }
    }

    static func routes(at stop: TransitStop, now: Date, time: TimeContext) -> [TransitRoute] {
        TisseoParser.routes(departures(at: [TransitStopChoice(stop: stop)], now: now, time: time, perRoute: 1))
    }

    static let disruptions: [TransitDisruption] = [
        TransitDisruption(
            id: "demo-1",
            title: "Tram T1 : bus de remplacement entre Arènes et Palais de Justice",
            content: "Travaux de voie ce week-end : des bus remplacent le tram entre Arènes et Palais de Justice.",
            url: nil, importance: .important, scope: "line", lines: [lineT1]
        ),
        TransitDisruption(
            id: "demo-2",
            title: "Ligne A : ascenseur hors service à Arènes",
            content: "L'ascenseur de la sortie Saint-Cyprien est en maintenance jusqu'à vendredi.",
            url: nil, importance: .normal, scope: "line", lines: [lineA]
        ),
        TransitDisruption(
            id: "demo-3",
            title: "Ligne 14 : déviation rue de Metz",
            content: "Arrêts Esquirol et Musée des Augustins non desservis.",
            url: nil, importance: .normal, scope: "line",
            lines: [TransitLine(id: "line:demo-14", shortName: "14")]
        ),
    ]
}
