import Foundation
import Testing
@testable import Totem

/// Laisse tourner les tâches du main actor (dont les `sleep` de `TestClock`, qui cèdent la main en boucle).
@MainActor
func letTasksRun(_ turns: Int = 30) async {
    for _ in 0..<turns { await Task.yield() }
}

@MainActor
struct HueCommandLaneTests {
    let clock = TestClock(Date(timeIntervalSince1970: 1))

    @Test func spacesStartsAndRecoversAfterIdleAndFailure() async throws {
        let lane = HueCommandLane(minInterval: 0.1, clock: clock)
        var starts: [String: TimeInterval] = [:]
        var tasks: [Task<Void, any Error>] = []
        for name in ["a", "b", "c"] {
            tasks.append(Task { try await lane.run { starts[name] = clock.now.timeIntervalSince1970 } })
            await letTasksRun(3)
        }
        for _ in 0..<4 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        for task in tasks { try await task.value }
        #expect(abs(starts["a"]! - 1.0) < 0.001)
        #expect(abs(starts["b"]! - 1.1) < 0.001)
        #expect(abs(starts["c"]! - 1.2) < 0.001)

        clock.advance(by: 5)
        let rested = clock.now.timeIntervalSince1970
        var restedStart: TimeInterval?
        try await lane.run { restedStart = clock.now.timeIntervalSince1970 }
        #expect(restedStart == rested)

        struct Boom: Error {}
        clock.advance(by: 1)
        await #expect(throws: Boom.self) { try await lane.run { throw Boom() } }
        clock.advance(by: 1)
        var recovered = false
        try await lane.run { recovered = true }
        #expect(recovered)
    }

    @Test func slowCommandDoesNotBlockTheNextOne() async throws {
        let lane = HueCommandLane(minInterval: 0.1, clock: clock)
        var order: [String] = []
        let slow = Task {
            try await lane.run {
                order.append("lente début")
                try await clock.sleep(for: .seconds(2))
                order.append("lente fin")
            }
        }
        await letTasksRun(5)
        let fast = Task { try await lane.run { order.append("rapide") } }
        for _ in 0..<3 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        try await fast.value
        #expect(order == ["lente début", "rapide"])
        clock.advance(by: 2)
        try await slow.value
        #expect(order.last == "lente fin")
    }

    @Test func sameKeyCommandsMergeWhileWaiting() async throws {
        let lane = HueCommandLane(minInterval: 1, clock: clock)
        var sent: [LightPatch] = []
        var tasks: [Task<Void, any Error>] = []
        for brightness in [10, 20, 30, 40] {
            tasks.append(Task {
                try await lane.run(key: "grouped_light/salon", patch: LightPatch(on: true, brightness: brightness)) { sent.append($0) }
            })
            await letTasksRun(3)
        }
        for _ in 0..<3 {
            await letTasksRun()
            clock.advance(by: 1)
        }
        for task in tasks { try await task.value }
        #expect(sent == [LightPatch(on: true, brightness: 10), LightPatch(on: true, brightness: 40)])
        #expect(lane.startedCount == 2)
    }

    /// CDC 5.1 : une commande par seconde et par `grouped_light`, deux groupes différents à 150 ms seulement.
    @Test func cadenceIsPerGroupWithASmallGlobalGap() {
        #expect(HueCadence.sameGroup == 1)
        #expect(HueCadence.group == 0.15)
        #expect(HueCadence.light == 0.1)
    }

    @Test func twoRoomsTouchedInARowLeaveWithinHalfASecond() async throws {
        let lane = HueCommandLane(minInterval: HueCadence.group, sameKeyInterval: HueCadence.sameGroup, clock: clock)
        var starts: [String: TimeInterval] = [:]
        var tasks: [Task<Void, any Error>] = []
        for key in ["grouped_light/salon", "grouped_light/chambre"] {
            tasks.append(Task {
                try await lane.run(key: key, patch: LightPatch(on: true)) { _ in starts[key] = clock.now.timeIntervalSince1970 }
            })
            await letTasksRun(5)
        }
        for _ in 0..<4 {
            await letTasksRun()
            clock.advance(by: 0.05)
        }
        for task in tasks { try await task.value }
        #expect(abs(starts["grouped_light/salon"]! - 1.0) < 0.001)
        #expect(abs(starts["grouped_light/chambre"]! - 1.15) < 0.001)
    }

    @Test func theSameRoomTwiceWaitsASecondAndMerges() async throws {
        let lane = HueCommandLane(minInterval: HueCadence.group, sameKeyInterval: HueCadence.sameGroup, clock: clock)
        var sent: [(LightPatch, TimeInterval)] = []
        var tasks: [Task<Void, any Error>] = []
        for on in [true, false, true, false] {
            tasks.append(Task {
                try await lane.run(key: "grouped_light/salon", patch: LightPatch(on: on)) {
                    sent.append(($0, clock.now.timeIntervalSince1970))
                }
            })
            await letTasksRun(5)
        }
        for _ in 0..<12 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        for task in tasks { try await task.value }
        #expect(sent.map(\.0) == [LightPatch(on: true), LightPatch(on: false)])
        #expect(abs(sent[1].1 - 2.0) < 0.001)
    }

    @Test func droppedCommandsEndAsSupersededAndNeverLeave() async throws {
        let lane = HueCommandLane(minInterval: 1, clock: clock)
        var sent: [String] = []
        let first = Task { try await lane.run(key: "light/a", patch: LightPatch(on: true)) { _ in sent.append("a") } }
        await letTasksRun(5)
        let waiting = Task { try await lane.run(key: "light/b", patch: LightPatch(on: true)) { _ in sent.append("b") } }
        await letTasksRun(5)
        let other = Task { try await lane.run(key: "light/c", patch: LightPatch(on: true)) { _ in sent.append("c") } }
        await letTasksRun(5)
        lane.drop(keys: ["light/a", "light/b"])
        await #expect(throws: HueCommandSuperseded.self) { try await waiting.value }
        for _ in 0..<3 {
            await letTasksRun()
            clock.advance(by: 1)
        }
        try await first.value
        try await other.value
        #expect(sent == ["a", "c"])
        #expect(lane.pendingCount == 0)
    }

    @Test func aNewerSceneReplacesTheOneStillWaiting() async throws {
        let lane = HueCommandLane(minInterval: 1, clock: clock)
        var sent: [String] = []
        let busy = Task { try await lane.run { sent.append("groupe") } }
        await letTasksRun(5)
        let older = Task { try await lane.run(replacingKey: "scene/salon") { sent.append("Soirée") } }
        await letTasksRun(5)
        let newer = Task { try await lane.run(replacingKey: "scene/salon") { sent.append("Lecture") } }
        await letTasksRun(5)
        await #expect(throws: HueCommandSuperseded.self) { try await older.value }
        for _ in 0..<3 {
            await letTasksRun()
            clock.advance(by: 1)
        }
        try await busy.value
        try await newer.value
        #expect(sent == ["groupe", "Lecture"])
    }

    @Test func groupsAreSpacedAndTheSameGroupWaitsASecond() async throws {
        let lane = HueCommandLane(minInterval: 0.3, sameKeyInterval: 1, clock: clock)
        var starts: [(String, TimeInterval)] = []
        var tasks: [Task<Void, any Error>] = []
        for key in ["a", "b", "a", "c"] {
            tasks.append(Task {
                try await lane.run(key: key, patch: LightPatch(on: false)) { _ in
                    starts.append((key, clock.now.timeIntervalSince1970))
                }
            })
            await letTasksRun(5)
        }
        for _ in 0..<12 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        for task in tasks { try await task.value }
        #expect(starts.map(\.0) == ["a", "b", "c", "a"])
        let expected: [TimeInterval] = [1.0, 1.3, 1.6, 2.0]
        for (start, time) in zip(starts, expected) {
            #expect(abs(start.1 - time) < 0.01)
        }
    }

    func serviceLane() -> HueCommandLane {
        HueCommandLane(paces: [
            .light: .init(interval: HueCadence.light),
            .group: .init(interval: HueCadence.group, sameKeyInterval: HueCadence.sameGroup),
        ], clock: clock)
    }

    func groupSlot(_ key: String, _ scope: Set<String>) -> HueCommandLane.Slot {
        .init(key: key, channel: .group, spacingKey: key, scope: scope)
    }

    func lightSlot(_ id: String) -> HueCommandLane.Slot {
        .init(key: "light/\(id)", channel: .light, scope: [id])
    }

    /// Une commande de lampe qui suit une commande de pièce encore en attente part après elle, même si la voie des
    /// lampes est plus rapide ; une lampe d'une autre pièce ne l'attend pas.
    @Test func aLampCommandWaitsBehindAnOlderRoomCommandOnItsLamps() async throws {
        let lane = serviceLane()
        var sent: [(String, TimeInterval)] = []
        let on = Task { try await lane.run(groupSlot("salon", ["a", "b"]), patch: LightPatch(on: true)) { _ in sent.append(("salon on", clock.now.timeIntervalSince1970)) } }
        await letTasksRun(5)
        clock.advance(by: 0.2)
        let off = Task { try await lane.run(groupSlot("salon", ["a", "b"]), patch: LightPatch(on: false)) { _ in sent.append(("salon off", clock.now.timeIntervalSince1970)) } }
        await letTasksRun(5)
        clock.advance(by: 0.2)
        let lamp = Task { try await lane.run(lightSlot("a"), patch: LightPatch(on: true)) { _ in sent.append(("a", clock.now.timeIntervalSince1970)) } }
        let other = Task { try await lane.run(lightSlot("c"), patch: LightPatch(on: true)) { _ in sent.append(("c", clock.now.timeIntervalSince1970)) } }
        for _ in 0..<12 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        for task in [on, off, lamp, other] { try await task.value }
        #expect(sent.map(\.0) == ["salon on", "c", "salon off", "a"])
        #expect(abs(sent[2].1 - 2.0) < 0.01)
        #expect(sent[3].1 >= sent[2].1)
    }

    /// Une commande partie sur les mêmes lampes retient la suivante jusqu'à sa réponse, au plus `HueCadence.answer`.
    @Test func aCommandWaitsForTheAnswerOfAnOverlappingOneButNotForever() async throws {
        let lane = serviceLane()
        var sent: [(String, TimeInterval)] = []
        let slow = Task {
            try await lane.run(groupSlot("salon", ["a"]), patch: LightPatch(on: false)) { _ in
                sent.append(("salon", clock.now.timeIntervalSince1970))
                try await clock.sleep(for: .seconds(5))
            }
        }
        await letTasksRun(5)
        let lamp = Task { try await lane.run(lightSlot("a"), patch: LightPatch(on: true)) { _ in sent.append(("a", clock.now.timeIntervalSince1970)) } }
        for _ in 0..<15 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        try await lamp.value
        #expect(sent.map(\.0) == ["salon", "a"])
        #expect(abs(sent[1].1 - 1 - HueCadence.answer) < 0.01)
        clock.advance(by: 5)
        try await slow.value
    }

    /// « Tout éteindre » redemandé derrière une pièce rallumée ne fusionne pas avec le premier : il partirait avant
    /// la pièce, qui finirait allumée.
    @Test func mergingNeverJumpsOverANewerGestureOnTheSameLamps() async throws {
        let lane = serviceLane()
        var sent: [String] = []
        let first = Task { try await lane.run(groupSlot("maison", ["a", "b"]), patch: LightPatch(on: false)) { _ in sent.append("maison off") } }
        await letTasksRun(5)
        let again = Task { try await lane.run(groupSlot("maison", ["a", "b"]), patch: LightPatch(on: false)) { _ in sent.append("maison off") } }
        await letTasksRun(5)
        let room = Task { try await lane.run(groupSlot("salon", ["a"]), patch: LightPatch(on: true)) { _ in sent.append("salon on") } }
        await letTasksRun(5)
        let last = Task { try await lane.run(groupSlot("maison", ["a", "b"]), patch: LightPatch(on: false)) { _ in sent.append("maison off") } }
        for _ in 0..<30 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        for task in [first, again, room, last] { try await task.value }
        #expect(sent == ["maison off", "maison off", "salon on", "maison off"])
    }

    /// La seconde d'écart d'une pièce vaut pour sa scène : une commande de pièce et une scène de la même pièce ne
    /// partent jamais à moins d'une seconde l'une de l'autre, dans l'ordre des gestes.
    @Test func aSceneSharesTheSecondOfItsRoom() async throws {
        let lane = serviceLane()
        var sent: [(String, TimeInterval)] = []
        let room = Task { try await lane.run(groupSlot("grouped_light/salon", ["a"]), patch: LightPatch(on: true)) { _ in sent.append(("salon", clock.now.timeIntervalSince1970)) } }
        await letTasksRun(5)
        let sceneSlot = HueCommandLane.Slot(key: "scene/salon", channel: .group, spacingKey: "grouped_light/salon", scope: ["a"])
        let scene = Task { try await lane.run(replacing: sceneSlot) { sent.append(("Soirée", clock.now.timeIntervalSince1970)) } }
        for _ in 0..<12 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        try await room.value
        try await scene.value
        #expect(sent.map(\.0) == ["salon", "Soirée"])
        #expect(abs(sent[1].1 - sent[0].1 - HueCadence.sameGroup) < 0.01)
    }

    /// Retirer une commande libère aussitôt celle qui attendait derrière elle sur les mêmes lampes.
    @Test func droppingACommandReleasesTheOneWaitingBehindIt() async throws {
        let lane = serviceLane()
        var sent: [(String, TimeInterval)] = []
        let first = Task { try await lane.run(groupSlot("salon", ["a"]), patch: LightPatch(on: true)) { _ in sent.append(("salon on", clock.now.timeIntervalSince1970)) } }
        await letTasksRun(5)
        clock.advance(by: 0.2)
        let waiting = Task { try await lane.run(groupSlot("salon", ["a"]), patch: LightPatch(on: false)) { _ in sent.append(("salon off", clock.now.timeIntervalSince1970)) } }
        await letTasksRun(5)
        let lamp = Task { try await lane.run(lightSlot("a"), patch: LightPatch(brightness: 10)) { _ in sent.append(("a", clock.now.timeIntervalSince1970)) } }
        await letTasksRun(5)
        #expect(sent.map(\.0) == ["salon on"])
        lane.drop(keys: ["salon"])
        await letTasksRun(10)
        try await first.value
        await #expect(throws: HueCommandSuperseded.self) { try await waiting.value }
        try await lamp.value
        #expect(sent.map(\.0) == ["salon on", "a"])
        #expect(abs(sent[1].1 - 1.2) < 0.001)
    }

    /// Un retrait sous condition garde ce que la commande plus récente ne couvre pas.
    @Test func dropKeepsWhatIsNotCovered() async throws {
        let lane = serviceLane()
        var sent: [String] = []
        let busy = Task { try await lane.run(lightSlot("x"), patch: LightPatch(on: true)) { _ in sent.append("x") } }
        await letTasksRun(5)
        let color = Task { try await lane.run(lightSlot("a"), patch: LightPatch(colorHex: "#FF0000")) { _ in sent.append("a") } }
        let on = Task { try await lane.run(lightSlot("b"), patch: LightPatch(on: true)) { _ in sent.append("b") } }
        await letTasksRun(5)
        lane.drop(keys: ["light/a", "light/b"]) { _, pending in LightPatch(on: true, brightness: 40).covers(pending!) }
        for _ in 0..<5 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        try await busy.value
        try await color.value
        await #expect(throws: HueCommandSuperseded.self) { try await on.value }
        #expect(sent == ["x", "a"])
    }

    @Test func coverageOfPatches() {
        #expect(LightPatch(on: false).covers(LightPatch(on: true, colorHex: "#FF0000")))
        #expect(LightPatch(on: true, brightness: 40).covers(LightPatch(on: false, brightness: 10)))
        #expect(!LightPatch(brightness: 40).covers(LightPatch(on: true)))
        #expect(!LightPatch(on: true, brightness: 40).covers(LightPatch(colorHex: "#FF0000")))
        #expect(LightPatch(mirek: 300).covers(LightPatch(colorHex: "#FF0000")))
    }

    /// L'appelant annulé ne retire pas sa commande : elle part à son tour et l'appelant se termine.
    @Test func aCancelledCallerStillSendsAndReturns() async throws {
        let lane = serviceLane()
        var sent: [String] = []
        let busy = Task { try await lane.run(groupSlot("salon", ["a"]), patch: LightPatch(on: true)) { _ in sent.append("salon") } }
        await letTasksRun(5)
        let caller = Task { try await lane.run(groupSlot("salon", ["a"]), patch: LightPatch(on: false)) { _ in sent.append("salon off") } }
        await letTasksRun(5)
        caller.cancel()
        for _ in 0..<12 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        try await busy.value
        try await caller.value
        #expect(sent == ["salon", "salon off"])
        #expect(lane.pendingCount == 0)
    }

    @Test func cancelAllFailsPendingCommands() async {
        let lane = HueCommandLane(minInterval: 1, clock: clock)
        let first = Task { try await lane.run {} }
        await letTasksRun(3)
        let second = Task { try await lane.run {} }
        await letTasksRun(3)
        lane.cancelAll()
        await #expect(throws: CancellationError.self) { try await second.value }
        _ = try? await first.value
        #expect(lane.pendingCount == 0)
    }
}

@MainActor
struct HueThrottleTests {
    let clock = TestClock(Date(timeIntervalSince1970: 1))

    @Test func sliderGestureSendsFewValuesAndTheLastOne() async {
        var sent: [Int] = []
        let throttle = HueThrottle<Int>(interval: 0.25, clock: clock) { sent.append($0) }
        for value in 1...100 {
            throttle.call(value)
            await letTasksRun(5)
            clock.advance(by: 0.01)
        }
        let duringGesture = sent.count
        for _ in 0..<5 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        #expect(sent.first == 1)
        #expect((4...5).contains(duringGesture), "\(sent)")
        #expect(sent.last == 100)
        #expect(sent.count <= 6)
    }

    @Test func flushSendsTheRetainedValueOnce() async {
        var sent: [Int] = []
        let throttle = HueThrottle<Int>(interval: 0.25, clock: clock) { sent.append($0) }
        throttle.call(1)
        throttle.call(2)
        throttle.call(3)
        throttle.flush()
        #expect(sent == [1, 3])
        for _ in 0..<5 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        #expect(sent == [1, 3])
    }

    @Test func cancelDropsTheRetainedValue() async {
        var sent: [Int] = []
        let throttle = HueThrottle<Int>(interval: 0.25, clock: clock) { sent.append($0) }
        throttle.call(1)
        throttle.call(2)
        throttle.cancel()
        for _ in 0..<5 {
            await letTasksRun()
            clock.advance(by: 0.1)
        }
        #expect(sent == [1])
    }
}

struct HueOverlayTests {
    let light = Light(id: "l", name: "Lampadaire", isOn: false, brightness: 50, colorHex: "#FFC46B", mirek: nil,
                      supportsColor: true, supportsTemperature: true, isReachable: true)

    @Test func modificationsAccumulateAndOnlyTheLatestSettles() {
        var overlay = LightOverlay()
        let first = overlay.push(LightPatch(on: true), for: "l")
        let second = overlay.push(LightPatch(brightness: 80), for: "l")
        #expect(overlay.apply(to: [light]).first?.isOn == true)
        #expect(overlay.apply(to: [light]).first?.brightness == 80)
        let staleSettled = overlay.settle("l", sequence: first)
        #expect(!staleSettled)
        #expect(!overlay.isEmpty)
        let latestSettled = overlay.settle("l", sequence: second)
        #expect(latestSettled)
        #expect(overlay.isEmpty)
        #expect(overlay.apply(to: [light]) == [light])
    }

    @Test func selectionFallsBackToFirstOnThenFirst() {
        let lights = [
            Light(id: "a", name: "A", isOn: false, brightness: 1, supportsColor: false, supportsTemperature: false, isReachable: true),
            Light(id: "b", name: "B", isOn: true, brightness: 1, supportsColor: false, supportsTemperature: false, isReachable: true),
        ]
        #expect(HueSelection.pick("a", in: lights, isOn: \.isOn)?.id == "a")
        #expect(HueSelection.pick("z", in: lights, isOn: \.isOn)?.id == "b")
        #expect(HueSelection.pick(nil, in: [lights[0]], isOn: \.isOn)?.id == "a")
        #expect(HueSelection.pick(nil, in: [Light](), isOn: \.isOn) == nil)
    }

    @Test func homeRoomsFollowTheSettings() {
        let rooms = [Room(id: "a", name: "A"), Room(id: "b", name: "B"), Room(id: "c", name: "C")]
        #expect(HueSelection.homeRooms(rooms, chosen: []).map(\.id) == ["a", "b", "c"])
        #expect(HueSelection.homeRooms(rooms, chosen: ["c", "x", "a"]).map(\.id) == ["c", "a"])
        #expect(HueSelection.homeRooms(rooms, chosen: ["x"]).map(\.id) == ["a", "b", "c"])
    }

    @Test func roomBrightnessAveragesLitDimmableLights() {
        var on = light
        on.isOn = true
        on.brightness = 30
        var other = light
        other.id = "m"
        other.brightness = 90
        #expect(HueSelection.roomBrightness([on, other]) == 30)
        on.isOn = false
        #expect(HueSelection.roomBrightness([on, other]) == 60)
        #expect(HueSelection.roomBrightness([]) == nil)
    }
}

struct HueBridgeRulesTests {
    @Test func pairingResponses() {
        #expect(HuePairingResponse.parse(Data(#"[{"success":{"username":"cle","clientkey":"ABC"}}]"#.utf8)) == .success(applicationKey: "cle", clientKey: "ABC"))
        #expect(HuePairingResponse.parse(Data(#"[{"error":{"type":101,"address":"","description":"link button not pressed"}}]"#.utf8)) == .linkButtonNotPressed)
        #expect(HuePairingResponse.parse(Data(#"[{"error":{"type":7,"description":"invalid value"}}]"#.utf8)) == .failure("invalid value"))
        #expect(HuePairingResponse.parse(Data("<html>".utf8)) == .failure("réponse inattendue"))
        #expect(String(decoding: HuePairingResponse.requestBody.encoded(), as: UTF8.self) == #"{"devicetype":"totem#ipad","generateclientkey":true}"#)
    }

    @Test func envelopeErrorsAreJoinedAndTruncated() {
        let json: HueJSON = ["data": [], "errors": [["description": "a"], ["description": "b"]]]
        #expect(HueEnvelope.summary(HueEnvelope.errors(json)) == "a; b")
        #expect(HueEnvelope.summary([String(repeating: "x", count: 400)]).count == 300)
    }

    @Test func backoffGrowsThenCaps() {
        #expect(HueBackoff.delay(afterFailures: 0) == 0)
        #expect(HueBackoff.delay(afterFailures: 1) == 1)
        #expect(HueBackoff.delay(afterFailures: 3) == 5)
        #expect(HueBackoff.delay(afterFailures: 50) == 60)
    }

    @Test func pinningAcceptsOnlyTheRecordedFingerprint() {
        let fingerprint = HuePinning.fingerprint(of: Data("certificat".utf8))
        #expect(fingerprint.count == 64)
        #expect(HuePinning.decide(presented: fingerprint, pinned: fingerprint.uppercased()) == .accept)
        #expect(HuePinning.decide(presented: fingerprint, pinned: HuePinning.fingerprint(of: Data("autre".utf8))) == .reject)
        #expect(HuePinning.decide(presented: fingerprint, pinned: nil) == .reject)
        #expect(HuePinning.decide(presented: nil, pinned: fingerprint) == .reject)
    }
}

struct LampLayoutTests {
    let lamp = Light(id: "l", name: "Lampadaire", roomId: "r", roomName: "Salon", isOn: true, brightness: 1,
                     supportsColor: false, supportsTemperature: false, isReachable: true)

    @Test func placeRoundsClampsAndReplaces() {
        var layout = LampLayout()
        layout.place(lamp, x: 3.14159, y: -2)
        #expect(layout.positions == [LampPosition(hueId: "l", name: "Lampadaire", room: "Salon", x: 3.14, y: 0)])
        layout.place(lamp, x: 75, y: 4.005)
        #expect(layout.positions.count == 1)
        #expect(layout.position(of: "l")?.x == 50)
        #expect(layout.position(of: "l")?.y == 4.01)
    }

    @Test func duplicatesAreDroppedOnLoad() {
        let layout = LampLayout(positions: [
            LampPosition(hueId: "l", name: "A", room: "", x: 1, y: 1),
            LampPosition(hueId: "m", name: "B", room: "", x: 2, y: 2),
            LampPosition(hueId: "l", name: "A", room: "", x: 3, y: 3),
        ])
        #expect(layout.positions.map(\.hueId) == ["m", "l"])
        #expect(layout.position(of: "l")?.x == 3)
    }

    @Test func reserveAndRemoval() {
        var other = lamp
        other.id = "m"
        var layout = LampLayout()
        layout.place(lamp, x: 1, y: 1)
        #expect(layout.unplaced([lamp, other]).map(\.id) == ["m"])
        layout.remove("l")
        #expect(layout.unplaced([lamp, other]).map(\.id) == ["l", "m"])
    }

    @Test func roomLabelsSitAboveTheirLamps() {
        var other = lamp
        other.id = "m"
        var layout = LampLayout()
        layout.place(lamp, x: 1, y: 2)
        layout.place(other, x: 3, y: 4)
        let labels = layout.roomLabels()
        #expect(labels.count == 1)
        #expect(labels.first == PlanRoomLabel(room: "Salon", x: 2, y: 2))
    }

    @Test func storageRoundTrip() throws {
        let store = InMemoryLocalStore()
        var layout = LampLayout()
        layout.place(lamp, x: 1.5, y: 2.25)
        try store.save(layout.positions, key: LampLayout.storeKey)
        let loaded = LampLayout(positions: store.load([LampPosition].self, key: LampLayout.storeKey) ?? [])
        #expect(loaded == layout)
    }
}

@MainActor
struct HueOffPlanTests {
    func lamp(_ id: String, room: String?, on: Bool = true) -> Light {
        Light(id: id, name: id, roomId: room, roomName: room, isOn: on, brightness: 50, colorHex: nil, mirek: nil,
              supportsColor: false, supportsTemperature: false, isReachable: true)
    }

    let rooms = [
        Room(id: "salon", name: "Salon", groupedLightId: "g-salon"),
        Room(id: "chambre", name: "Chambre", groupedLightId: "g-chambre"),
        Room(id: "cuisine", name: "Cuisine", groupedLightId: "g-cuisine"),
        Room(id: "bureau", name: "Bureau", groupedLightId: "g-bureau"),
    ]

    @Test func homeGroupWhenTheChargerIsOff() {
        let lights = [lamp("l1", room: "salon"), lamp("prise", room: "bureau", on: false)]
        let plan = HueOffPlan.make(lights: lights, rooms: rooms, chargerId: "prise", homeGroupId: "g-maison")
        #expect(plan.groups.map(\.groupId) == ["g-maison"])
        #expect(plan.lightIds.isEmpty)
    }

    @Test func manyLampsGoRoomByRoomAndTheChargerRoomLampByLamp() {
        let lights = [
            lamp("s1", room: "salon"), lamp("s2", room: "salon"), lamp("s3", room: "salon"),
            lamp("c1", room: "chambre"), lamp("c2", room: "chambre"),
            lamp("k1", room: "cuisine"),
            lamp("b1", room: "bureau"), lamp("prise", room: "bureau"),
            lamp("seule", room: nil),
        ]
        let plan = HueOffPlan.make(lights: lights, rooms: rooms, chargerId: "prise", homeGroupId: "g-maison")
        #expect(plan.groups.map(\.groupId) == ["g-salon", "g-chambre", "g-cuisine"])
        #expect(plan.lightIds == ["b1", "seule"])
        #expect(abs(plan.duration - 0.3) < 1e-9)
    }

    @Test func fewLampsGoLampByLamp() {
        let lights = [lamp("s1", room: "salon"), lamp("c1", room: "chambre"), lamp("k1", room: "cuisine"), lamp("prise", room: nil)]
        let plan = HueOffPlan.make(lights: lights, rooms: rooms, chargerId: "prise", homeGroupId: "g-maison")
        #expect(plan.groups.isEmpty)
        #expect(plan.lightIds == ["s1", "c1", "k1"])
    }

    @Test func nothingToDoWhenOnlyTheChargerIsOn() {
        let lights = [lamp("s1", room: "salon", on: false), lamp("prise", room: "bureau")]
        let plan = HueOffPlan.make(lights: lights, rooms: rooms, chargerId: "prise", homeGroupId: "g-maison")
        #expect(plan.isEmpty)
    }
}
