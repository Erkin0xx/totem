import Foundation

/// Pont Hue en local : CLIP v2, flux d'événements, cadence limitée, réponse optimiste.
@MainActor
@Observable
final class LiveHueService: HueService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var connection = HueConnection.notConfigured
    private(set) var lights: [Light] = []
    private(set) var rooms: [Room] = []
    private(set) var zones: [Zone] = []
    private(set) var scenes: [HueScene] = []
    private(set) var lastError: String?

    var chargerPlugId: Light.ID? { settings.value.hue.chargerPlugId }

    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let transport: any HueTransport
    @ObservationIgnored private let discovery: any HueBridgeDiscovery
    @ObservationIgnored private let lane: HueCommandLane

    @ObservationIgnored private var resources = HueResources()
    @ObservationIgnored private var overlay = LightOverlay()
    @ObservationIgnored private var baseLights: [Light] = []
    @ObservationIgnored private var homeGroupId: String?
    @ObservationIgnored private var applicationKey: String?
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var errorTask: Task<Void, Never>?

    static let requestTimeout: TimeInterval = 10
    /// Le pont n'envoie rien quand rien ne bouge : au-delà de ce silence on relit tout et on rouvre le flux.
    static let streamIdleTimeout: TimeInterval = 300
    static let pairingWindow: TimeInterval = 30
    static let errorDisplay: Duration = .seconds(6)

    init(
        environment: ServiceEnvironment,
        settings: SettingsStore,
        transport: any HueTransport = PinnedHueTransport(),
        discovery: any HueBridgeDiscovery = BonjourBridgeDiscovery()
    ) {
        clock = environment.clock
        secrets = environment.secrets
        self.settings = settings
        self.transport = transport
        self.discovery = discovery
        lane = HueCommandLane(paces: [
            .light: .init(interval: HueCadence.light),
            .group: .init(interval: HueCadence.group, sameKeyInterval: HueCadence.sameGroup),
        ], clock: environment.clock)
    }

    private var host: String? { settings.value.hue.bridgeHost }

    // MARK: Cycle de vie

    func start() async {
        applicationKey = secrets.string(for: .hueApplicationKey)
        guard host != nil, applicationKey != nil else {
            cancelLoop()
            connection = .notConfigured
            health = .notConfigured("Pont Hue à relier dans Réglages, Lumières.")
            return
        }
        // Retour au premier plan : le flux a pu mourir en silence pendant la veille, on relit tout et on le rouvre.
        cancelLoop()
        transport.pin(secrets.string(for: .hueCertificateFingerprint))
        if connection == .notConfigured { connection = .connecting }
        let current = generation
        loopTask = Task { [weak self] in
            await self?.runLoop(generation: current)
        }
    }

    func stop() {
        cancelLoop()
        lane.cancelAll()
    }

    private func cancelLoop() {
        generation += 1
        loopTask?.cancel()
        loopTask = nil
    }

    private func isCurrent(_ generation: Int) -> Bool {
        !Task.isCancelled && generation == self.generation
    }

    private func runLoop(generation: Int) async {
        var readFailures = 0
        var streamFailures = 0
        while isCurrent(generation) {
            let delay: TimeInterval
            do {
                // Flux ouvert avant la lecture complète : ce qui change pendant la lecture attend dans le flux.
                let events = try openEvents()
                try await refreshAll(generation: generation)
                readFailures = 0
                setConnected()
                let opened = clock.now
                do {
                    try await listen(events, generation: generation)
                    // Une annulation (arrêt, retour au premier plan) termine aussi le flux sans erreur.
                    guard isCurrent(generation) else { return }
                    Log.hue.info("Flux d'événements fermé par le pont, réouverture")
                } catch {
                    guard isCurrent(generation), !(error is CancellationError) else { return }
                    // Le flux peut tomber sans que le pont soit perdu : la relecture qui suit tranchera.
                    Log.hue.notice("Flux d'événements interrompu : \(error.localizedDescription, privacy: .public)")
                }
                streamFailures = clock.now.timeIntervalSince(opened) < 5 ? streamFailures + 1 : 0
                delay = HueBackoff.delay(afterFailures: max(1, streamFailures))
            } catch {
                guard isCurrent(generation), !(error is CancellationError) else { return }
                readFailures += 1
                handleLoopError(error)
                delay = HueBackoff.delay(afterFailures: readFailures)
            }
            do {
                try await clock.sleep(for: .milliseconds(Int64(delay * 1000)))
            } catch {
                return
            }
        }
    }

    private func setConnected() {
        if connection != .connected { Log.hue.info("Pont Hue relié") }
        connection = .connected
        health = .ok
    }

    private func handleLoopError(_ error: any Error) {
        let message: String
        switch error {
        case HueError.certificateMismatch:
            message = HueError.certificateMismatch.localizedDescription
        case let error as HueRequestError where error.isUnauthorized:
            message = HueError.keyRejected.localizedDescription
        default:
            message = "Pont Hue injoignable. Nouvelle tentative automatique."
        }
        Log.hue.error("Pont Hue indisponible : \(error.localizedDescription, privacy: .public)")
        connection = .unreachable(message)
        health = .unavailable(message)
    }

    // MARK: Lecture complète

    private func refreshAll(generation: Int) async throws {
        var requests: [(String, URLRequest)] = []
        for type in HueResources.trackedTypes {
            requests.append((type, try makeRequest("GET", "/clip/v2/resource/\(type)")))
        }
        let transport = self.transport
        let results = try await withThrowingTaskGroup(of: (String, Result<[HueJSON], any Error>).self) { group in
            for (type, request) in requests {
                group.addTask {
                    do {
                        let json = try await Self.send(request, transport: transport)
                        return (type, .success(HueEnvelope.data(json)))
                    } catch {
                        return (type, .failure(error))
                    }
                }
            }
            var collected: [String: Result<[HueJSON], any Error>] = [:]
            for try await (type, result) in group { collected[type] = result }
            return collected
        }
        guard generation == self.generation else { throw CancellationError() }
        var next = HueResources()
        for type in HueResources.trackedTypes {
            switch results[type] {
            case .success(let items):
                let ignored = next.replace(type, with: items)
                if ignored > 0 { Log.hue.warning("\(ignored) ressource(s) \(type, privacy: .public) illisible(s) ignorée(s)") }
            case .failure(let error):
                // Sans statut de connectivité, toutes les lampes sont considérées joignables.
                guard type == "zigbee_connectivity" else { throw error }
                Log.hue.warning("Connectivité des lampes illisible : \(error.localizedDescription, privacy: .public)")
            case nil:
                break
            }
        }
        resources = next
        publish()
        Log.hue.info("État du pont lu : \(self.baseLights.count) lampes, \(self.rooms.count) pièces, \(self.scenes.count) scènes")
    }

    // MARK: Flux d'événements

    private func openEvents() throws -> AsyncThrowingStream<Data, any Error> {
        var request = try makeRequest("GET", "/eventstream/clip/v2", timeout: Self.streamIdleTimeout)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        return transport.events(for: request)
    }

    private func listen(_ events: AsyncThrowingStream<Data, any Error>, generation: Int) async throws {
        var parser = HueSSEParser()
        for try await chunk in events {
            guard generation == self.generation else { throw CancellationError() }
            var changed = false
            for message in parser.feed(chunk) {
                for event in HueEvent.decode(message.data) where resources.apply(event) {
                    changed = true
                }
            }
            if changed { publish() }
        }
    }

    /// Recalcule le modèle exposé ; n'écrit que ce qui change pour épargner les vues.
    private func publish() {
        baseLights = HueMapping.lights(from: resources)
        homeGroupId = HueMapping.homeGroupId(from: resources)
        let nextRooms = HueMapping.rooms(from: resources)
        if nextRooms != rooms { rooms = nextRooms }
        let nextZones = HueMapping.zones(from: resources)
        if nextZones != zones { zones = nextZones }
        let nextScenes = HueMapping.scenes(from: resources)
        if nextScenes != scenes { scenes = nextScenes }
        publishLights()
    }

    private func publishLights() {
        let shown = overlay.apply(to: baseLights)
        if shown != lights { lights = shown }
    }

    // MARK: Commandes

    func setLight(_ id: Light.ID, _ patch: LightPatch) async throws {
        guard !patch.isEmpty else { throw HueError.nothingToChange }
        try ensureConfigured()
        guard let light = baseLights.first(where: { $0.id == id }) else { throw HueError.lightNotFound }
        try HueMapping.validate(patch, for: light)
        let sequence = overlay.push(patch, for: id)
        publishLights()
        do {
            try await lane.run(Self.lightSlot(id), patch: patch) { [weak self] merged in
                try await self?.putLight(id, merged)
            }
            overlay.settle(id, sequence: sequence)
            publishLights()
        } catch is HueCommandSuperseded {
            overlay.settle(id, sequence: sequence)
            publishLights()
        } catch {
            overlay.settle(id, sequence: sequence)
            publishLights()
            guard !(error is CancellationError) else { throw error }
            Log.hue.error("Commande de lampe en échec : \(error.localizedDescription, privacy: .public)")
            let failure = HueError.lightDidNotRespond(light.name)
            report(failure)
            throw failure
        }
    }

    private func putLight(_ id: Light.ID, _ patch: LightPatch) async throws {
        guard let light = baseLights.first(where: { $0.id == id }) else { throw HueError.lightNotFound }
        let body = try HueMapping.patchToClip(patch, for: light)
        try await put("light", id, body)
        resources.merge(HueMapping.expectedState(after: body), into: "light", id: id)
        baseLights = HueMapping.lights(from: resources)
    }

    func setRoom(_ id: Room.ID, _ patch: LightPatch) async throws {
        guard !patch.isEmpty else { throw HueError.nothingToChange }
        try ensureConfigured()
        guard let room = rooms.first(where: { $0.id == id }) else { throw HueError.roomNotFound }
        let members = baseLights.filter { $0.roomId == id }
        // État affiché : une commande de la règle de charge encore en attente compte déjà.
        if let on = patch.on, let charger = lights.first(where: { $0.id == chargerPlugId && $0.roomId == id }), charger.isOn != on {
            // Le groupe de la pièce basculerait aussi la prise du chargeur, que seule la règle de charge
            // pilote (décision 004) : lampe par lampe, sans elle.
            let others = members.filter { $0.id != charger.id && (on || $0.isOn) }
            try await sendSingles(others, patch)
            return
        }
        guard let groupId = room.groupedLightId else {
            // Pièce sans groupe annoncé (pont en cours de mise à jour) : lampe par lampe plutôt que rien. Sans
            // allumage, seules les lampes allumées sont réglées, comme le ferait le groupe.
            let lit = Set(lights.filter(\.isOn).map(\.id))
            let targets = members.filter { $0.id != chargerPlugId && (patch.on == true || lit.contains($0.id)) }
            try await sendSingles(targets, patch)
            return
        }
        try await sendGroup(groupId, patch, members: members, failure: .lightsDidNotRespond)
    }

    private func sendSingles(_ targets: [Light], _ patch: LightPatch) async throws {
        var tasks: [Task<Bool, Never>] = []
        for light in targets {
            let restricted = HueMapping.restricted(patch, to: light)
            tasks.append(Task { await Self.succeeds { try await self.sendSingle(light, restricted) } })
        }
        var failed = false
        for task in tasks where await !task.value { failed = true }
        if failed {
            report(.lightsDidNotRespond)
            throw HueError.lightsDidNotRespond
        }
    }

    /// Plan calculé sur l'état affiché (optimiste) : une pièce dont l'allumage attend encore son tour est éteinte
    /// aussi, sa commande de groupe fusionnant avec l'extinction ou partant avant elle.
    func allOff() async throws {
        try ensureConfigured()
        let off = LightPatch(on: false)
        let shown = lights
        let plan = HueOffPlan.make(lights: shown, rooms: rooms, chargerId: chargerPlugId, homeGroupId: homeGroupId)
        var tasks: [Task<Bool, Never>] = []
        for group in plan.groups {
            let members = shown.filter { group.memberIds.contains($0.id) }
            tasks.append(Task { await Self.succeeds { try await self.sendGroup(group.groupId, off, members: members, failure: nil) } })
        }
        for light in shown where plan.lightIds.contains(light.id) {
            tasks.append(Task { await Self.succeeds { try await self.sendSingle(light, off) } })
        }
        var failed = false
        for task in tasks where await !task.value { failed = true }
        if failed {
            report(.lightsDidNotRespond)
            throw HueError.lightsDidNotRespond
        }
    }

    /// « Tout allumer » : pièces par leur groupe, et lampe par lampe celles qui n'ont pas de groupe ou tiennent la
    /// prise du chargeur (`HueHomeRules.allOnPlan`). Un seul message si des lampes ne répondent pas.
    func allOn() async throws {
        try ensureConfigured()
        let shown = lights
        let plan = HueHomeRules.allOnPlan(rooms: rooms, lights: shown, chargerId: chargerPlugId)
        let on = LightPatch(on: true)
        var tasks = plan.roomIds.map { id in Task { await Self.succeeds { try await self.setRoom(id, on) } } }
        let singles = shown.filter { plan.lightIds.contains($0.id) }
        if !singles.isEmpty {
            tasks.append(Task { await Self.succeeds { try await self.sendSingles(singles, on) } })
        }
        var failed = false
        for task in tasks where await !task.value { failed = true }
        if failed { throw HueError.lightsDidNotRespond }
    }

    /// Commande d'un `grouped_light`, avec réponse optimiste sur ses lampes. Les commandes de ces lampes et la scène
    /// de la pièce qui attendent encore leur tour sont retirées si celle-ci les couvre entièrement (pièce éteinte
    /// pendant que « Tout allumer » la rallumait lampe par lampe) ; sinon elles partent avant elle, dans l'ordre des
    /// gestes (`HueCommandLane`) : une luminosité de pièce n'efface ni une scène ni une couleur de lampe.
    private func sendGroup(_ groupId: String, _ patch: LightPatch, members: [Light], failure: HueError?) async throws {
        let sequences = members.map { light in
            (light.id, overlay.push(HueMapping.restricted(patch, to: light), for: light.id))
        }
        publishLights()
        let memberIds = members.map(\.id)
        let membersByKey = Dictionary(members.map { (Self.lightKey($0.id), $0) }, uniquingKeysWith: { first, _ in first })
        lane.drop(keys: replacedLightKeys(memberIds).union([Self.sceneKey(groupId)])) { key, pending in
            guard let light = membersByKey[key], let pending else { return patch.on == false }
            return HueMapping.restricted(patch, to: light).covers(pending)
        }
        let slot = HueCommandLane.Slot(key: Self.groupKey(groupId), channel: .group, spacingKey: Self.groupKey(groupId),
                                       scope: Set(memberIds))
        do {
            try await lane.run(slot, patch: patch) { [weak self] merged in
                try await self?.putGroup(groupId, merged, memberIds: memberIds)
            }
            for (id, sequence) in sequences { overlay.settle(id, sequence: sequence) }
            publishLights()
        } catch is HueCommandSuperseded {
            for (id, sequence) in sequences { overlay.settle(id, sequence: sequence) }
            publishLights()
        } catch {
            for (id, sequence) in sequences { overlay.settle(id, sequence: sequence) }
            publishLights()
            guard !(error is CancellationError) else { throw error }
            Log.hue.error("Commande de groupe en échec : \(error.localizedDescription, privacy: .public)")
            if let failure { report(failure) }
            throw failure ?? error
        }
    }

    private func putGroup(_ groupId: String, _ patch: LightPatch, memberIds: [Light.ID]) async throws {
        try await put("grouped_light", groupId, HueMapping.groupBody(patch))
        for id in memberIds {
            guard let light = baseLights.first(where: { $0.id == id }) else { continue }
            let body = HueMapping.groupBody(HueMapping.restricted(patch, to: light))
            resources.merge(HueMapping.expectedState(after: body), into: "light", id: id)
        }
        baseLights = HueMapping.lights(from: resources)
    }

    private func sendSingle(_ light: Light, _ patch: LightPatch) async throws {
        let sequence = overlay.push(patch, for: light.id)
        publishLights()
        defer {
            overlay.settle(light.id, sequence: sequence)
            publishLights()
        }
        do {
            try await lane.run(Self.lightSlot(light.id), patch: patch) { [weak self] merged in
                try await self?.putLight(light.id, merged)
            }
        } catch is HueCommandSuperseded {
        }
    }

    private static func lightKey(_ id: Light.ID) -> String { "light/\(id)" }
    private static func groupKey(_ groupId: String) -> String { "grouped_light/\(groupId)" }
    private static func sceneKey(_ groupId: String) -> String { "scene/\(groupId)" }

    private static func lightSlot(_ id: Light.ID) -> HueCommandLane.Slot {
        HueCommandLane.Slot(key: lightKey(id), channel: .light, scope: [id])
    }

    /// Commandes de lampes qu'une commande de pièce ou une scène retire de la file, sauf celle de la prise du
    /// chargeur : seule la règle de charge la pilote (décision 004), sa commande ne doit jamais se perdre.
    private func replacedLightKeys(_ ids: some Sequence<Light.ID>) -> Set<String> {
        Set(ids.filter { $0 != chargerPlugId }.map(Self.lightKey))
    }

    /// `grouped_light` de la pièce ou de la zone d'une scène : scène et commande de pièce partagent sa seconde.
    private func sceneGroupId(_ scene: HueScene) -> String? {
        guard let groupId = scene.roomId else { return nil }
        return rooms.first { $0.id == groupId }?.groupedLightId ?? zones.first { $0.id == groupId }?.groupedLightId
    }

    /// Lampes de la pièce ou de la zone d'une scène.
    private func sceneMemberIds(_ scene: HueScene) -> Set<Light.ID> {
        guard let groupId = scene.roomId else { return [] }
        var ids = Set(baseLights.filter { $0.roomId == groupId }.map(\.id))
        ids.formUnion(zones.first { $0.id == groupId }?.lightIds ?? [])
        return ids
    }

    /// Une scène par pièce dans la file : redemandée avant son départ, seule la dernière part ; la même scène
    /// relancée d'ailleurs rejoint celle qui attend et compte comme partie pour ses deux lanceurs. Ne sont retirées
    /// que les commandes en attente qu'elle couvre : celles des lampes que ses actions règlent, et celle de sa pièce
    /// si ses actions règlent toutes les lampes de la pièce. Scène et pièce partagent la seconde du `grouped_light`.
    ///
    /// Prise du chargeur : le rappel d'une scène règle toutes les lampes de ses actions, et le CLIP v2 ne permet pas
    /// d'en exclure une. Si la scène changerait l'état de la prise, elle part lampe par lampe sans elle, à la cadence
    /// des lampes, pour ne jamais couper l'alimentation de l'iPad, même un instant. Sinon elle est rappelée, puis la
    /// prise reçoit l'état de la règle de charge si le rappel a pu la basculer, échec compris.
    @discardableResult
    func activateScene(_ id: HueScene.ID) async throws -> Bool {
        try ensureConfigured()
        guard let scene = scenes.first(where: { $0.id == id }) else { throw HueError.sceneNotFound }
        let actions = HueMapping.sceneActions(id, in: resources)
        let actionIds = Set(actions.map(\.lightId))
        let members = sceneMemberIds(scene)
        let lightIds = members.union(actionIds)
        let groupId = sceneGroupId(scene)
        let key = Self.sceneKey(groupId ?? scene.roomId ?? id)
        var covered = replacedLightKeys(actionIds)
        if let groupId, !actionIds.isEmpty, members.subtracting([chargerPlugId].compactMap { $0 }).isSubset(of: actionIds) {
            covered.insert(Self.groupKey(groupId))
        }
        lane.drop(keys: covered)
        let charger = chargerPlugId.flatMap { lightIds.contains($0) ? $0 : nil }
        let plugAction = charger.flatMap { charger in actions.first { $0.lightId == charger }?.action["on"]?["on"]?.bool }
        let plugShown = charger.flatMap { charger in lights.first { $0.id == charger }?.isOn }
        let operation: @MainActor () async throws -> Void
        let slot: HueCommandLane.Slot
        let plugRestore = PlugRestore()
        if let plugAction, let plugShown, plugAction != plugShown {
            let steps = actions.filter { $0.lightId != charger }
            slot = HueCommandLane.Slot(key: key, channel: .light, scope: lightIds, requests: max(1, steps.count))
            operation = { [weak self] in try await self?.applyLampByLamp(steps) }
        } else {
            slot = HueCommandLane.Slot(key: key, channel: .group, spacingKey: groupId.map(Self.groupKey) ?? key,
                                       scope: lightIds)
            operation = { [weak self] in
                guard let self else { return }
                // Lu avant le rappel : le flux d'événements peut annoncer la prise basculée avant la réponse.
                // Noté avant l'envoi : un rappel en échec a pu être joué quand même par le pont.
                if let charger, let wanted = self.lights.first(where: { $0.id == charger })?.isOn,
                   plugAction.map({ $0 != wanted }) ?? true {
                    plugRestore.isOn = wanted
                }
                try await self.put("scene", id, HueMapping.sceneRecallBody)
                for (lightId, action) in HueMapping.sceneActions(id, in: self.resources) {
                    self.resources.merge(HueMapping.expectedState(after: action), into: "light", id: lightId)
                }
                self.publish()
                if let charger, self.baseLights.first(where: { $0.id == charger })?.isOn == plugRestore.isOn {
                    plugRestore.isOn = nil
                }
            }
        }
        do {
            try await lane.run(replacing: slot, identity: id, operation)
        } catch is HueCommandSuperseded {
            return false
        } catch {
            if !(error is CancellationError) {
                Log.hue.error("Scène en échec : \(error.localizedDescription, privacy: .public)")
                report(.sceneFailed)
            }
            try await restorePlug(charger, plugRestore, reportFailure: false)
            if error is CancellationError { throw CancellationError() }
            throw HueError.sceneFailed
        }
        try await restorePlug(charger, plugRestore, reportFailure: true)
        return true
    }

    /// Scène appliquée lampe par lampe : chaque action part comme une commande de lampe, à `HueCadence.light`
    /// d'écart (la file lui a réservé autant de créneaux). Toutes partent ; un échec fait échouer la scène.
    private func applyLampByLamp(_ steps: [(lightId: Light.ID, action: HueJSON)]) async throws {
        let begin = clock.now
        var tasks: [Task<Bool, Never>] = []
        for index in steps.indices {
            let lightId = steps[index].lightId
            let action = steps[index].action
            let departure = begin.addingTimeInterval(Double(index) * HueCadence.light)
            tasks.append(Task {
                await Self.succeeds {
                    try await self.clock.sleep(until: departure)
                    try await self.put("light", lightId, action)
                    self.resources.merge(HueMapping.expectedState(after: action), into: "light", id: lightId)
                }
            })
        }
        var sent = true
        for task in tasks where await !task.value { sent = false }
        publish()
        if !sent { throw HueError.sceneFailed }
    }

    /// Rend à la prise du chargeur l'état noté par le rappel, sauf si une commande de la règle de charge attend
    /// déjà son tour derrière la scène : elle décide.
    private func restorePlug(_ charger: Light.ID?, _ restore: PlugRestore, reportFailure: Bool) async throws {
        guard let charger, let wanted = restore.isOn, overlay.patch(for: charger) == nil,
              let plug = baseLights.first(where: { $0.id == charger }) else { return }
        do {
            try await sendSingle(plug, LightPatch(on: wanted))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Log.hue.error("Prise du chargeur non rétablie après la scène : \(error.localizedDescription, privacy: .public)")
            if reportFailure { report(.lightDidNotRespond(plug.name)) }
        }
    }

    /// État de la prise du chargeur à rétablir après une scène, noté par l'opération de rappel.
    private final class PlugRestore {
        var isOn: Bool?
    }

    func playEffect(_ effect: LightEffect, on lightId: Light.ID) async throws {
        try ensureConfigured()
        guard let light = baseLights.first(where: { $0.id == lightId }) else { throw HueError.lightNotFound }
        guard light.effects.contains(effect) else { throw HueError.effectUnsupported }
        try await lightCommand(light, HueMapping.effectBody(effect))
    }

    func stopEffect(on lightId: Light.ID) async throws {
        try ensureConfigured()
        guard let light = baseLights.first(where: { $0.id == lightId }) else { throw HueError.lightNotFound }
        guard let active = light.activeEffect else { return }
        try await lightCommand(light, HueMapping.stopEffectBody(timed: active.isTimed))
    }

    func blink(_ lightId: Light.ID) async throws {
        try ensureConfigured()
        guard let light = baseLights.first(where: { $0.id == lightId }) else { throw HueError.lightNotFound }
        try await lightCommand(light, HueMapping.blinkBody)
    }

    private func lightCommand(_ light: Light, _ body: HueJSON) async throws {
        do {
            try await lane.run(HueCommandLane.Slot(channel: .light, scope: [light.id])) { [weak self] in
                guard let self else { return }
                try await self.put("light", light.id, body)
                self.resources.merge(HueMapping.expectedState(after: body), into: "light", id: light.id)
                self.publish()
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Log.hue.error("Commande de lampe en échec : \(error.localizedDescription, privacy: .public)")
            report(.lightDidNotRespond(light.name))
            throw HueError.lightDidNotRespond(light.name)
        }
    }

    // MARK: Instantané

    func snapshot(_ lightIds: [Light.ID]) -> LightSnapshot {
        let states = lights.filter { lightIds.contains($0.id) }.map {
            LightState(lightId: $0.id, isOn: $0.isOn, brightness: $0.brightness, colorHex: $0.colorHex, mirek: $0.mirek,
                       activeEffect: $0.activeEffect)
        }
        return LightSnapshot(takenAt: clock.now, states: states)
    }

    func restore(_ snapshot: LightSnapshot) async throws {
        var tasks: [Task<Bool, Never>] = []
        for state in snapshot.states {
            guard let light = baseLights.first(where: { $0.id == state.lightId }) else { continue }
            var patch = LightPatch(on: state.isOn)
            if state.isOn {
                if light.supportsDimming { patch.brightness = state.brightness }
                if let mirek = state.mirek, light.supportsTemperature {
                    patch.mirek = mirek
                } else if let hex = state.colorHex, light.supportsColor {
                    patch.colorHex = hex
                }
            }
            tasks.append(Task {
                await Self.succeeds {
                    try await self.setLight(light.id, patch)
                    guard state.isOn else { return }
                    try await self.restoreEffect(state.activeEffect, on: light.id)
                }
            })
        }
        var failed = false
        for task in tasks where await !task.value { failed = true }
        if failed { throw HueError.lightsDidNotRespond }
    }

    private func restoreEffect(_ snapshotEffect: LightEffect?, on lightId: Light.ID) async throws {
        let current = baseLights.first { $0.id == lightId }?.activeEffect
        guard current != snapshotEffect else { return }
        let wanted = HueMapping.restorableEffect(snapshotEffect)
        guard current != wanted else { return }
        if let wanted {
            try await playEffect(wanted, on: lightId)
        } else {
            try await stopEffect(on: lightId)
        }
    }

    // MARK: Appairage

    func discoverBridges() async -> [BridgeCandidate] {
        await discovery.discover(timeout: 4)
    }

    func pair(host rawHost: String) async throws {
        guard let host = HueHost.normalize(rawHost), let url = URL(string: "https://\(host)/api") else {
            throw HueError.invalidHost
        }
        var request = URLRequest(url: url, timeoutInterval: Self.requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = HuePairingResponse.requestBody.encoded()
        let deadline = clock.now.addingTimeInterval(Self.pairingWindow)
        Log.hue.info("Appairage avec le pont \(host, privacy: .private)")
        while true {
            try Task.checkCancellation()
            let result: (data: Data, response: HTTPURLResponse, fingerprint: String?)
            do {
                result = try await transport.firstContact(request)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                Log.hue.error("Appairage : pont injoignable (\(error.localizedDescription, privacy: .public))")
                throw HueError.bridgeUnreachable
            }
            switch HuePairingResponse.parse(result.data) {
            case .success(let key, let clientKey):
                guard let fingerprint = result.fingerprint else { throw HueError.certificateMismatch }
                try finishPairing(host: host, key: key, clientKey: clientKey, fingerprint: fingerprint)
                return
            case .linkButtonNotPressed:
                guard clock.now < deadline else { throw HueError.pairingButtonNotPressed }
                try await clock.sleep(for: .seconds(1))
            case .failure(let detail):
                throw HueError.pairingFailed(detail)
            }
        }
    }

    private func finishPairing(host: String, key: String, clientKey: String?, fingerprint: String) throws {
        stop()
        try secrets.set(key, for: .hueApplicationKey)
        try secrets.set(clientKey, for: .hueClientKey)
        try secrets.set(fingerprint, for: .hueCertificateFingerprint)
        settings.value.hue.bridgeHost = host
        Log.hue.info("Pont Hue appairé")
        connection = .connecting
        health = .loading
        Task { await self.start() }
    }

    func unpair() {
        stop()
        try? secrets.set(nil, for: .hueApplicationKey)
        try? secrets.set(nil, for: .hueClientKey)
        try? secrets.set(nil, for: .hueCertificateFingerprint)
        transport.pin(nil)
        applicationKey = nil
        resources = HueResources()
        overlay.removeAll()
        publish()
        connection = .notConfigured
        health = .notConfigured("Pont Hue à relier dans Réglages, Lumières.")
        Log.hue.info("Pont Hue oublié")
    }

    // MARK: Requêtes

    private func ensureConfigured() throws {
        guard host != nil, applicationKey != nil else { throw HueError.notConnected }
    }

    private func makeRequest(_ method: String, _ path: String, body: HueJSON? = nil, timeout: TimeInterval = requestTimeout) throws -> URLRequest {
        guard let host, let applicationKey, let url = URL(string: "https://\(host)\(path)") else { throw HueError.notConnected }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(applicationKey, forHTTPHeaderField: "hue-application-key")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body.encoded()
        }
        return request
    }

    private func put(_ type: String, _ id: String, _ body: HueJSON) async throws {
        let request = try makeRequest("PUT", "/clip/v2/resource/\(type)/\(id)", body: body)
        _ = try await Self.send(request, transport: transport)
    }

    /// Envoie une requête et lit l'enveloppe ; un 2xx avec des erreurs est un succès partiel.
    nonisolated private static func send(_ request: URLRequest, transport: any HueTransport) async throws -> HueJSON {
        let (data, response) = try await transport.data(for: request)
        let json = try? HueJSON.parse(data)
        let errors = HueEnvelope.errors(json)
        guard (200..<300).contains(response.statusCode) else {
            throw HueRequestError.status(response.statusCode, HueEnvelope.summary(errors))
        }
        if !errors.isEmpty {
            Log.hue.warning("Succès partiel du pont : \(HueEnvelope.summary(errors), privacy: .public)")
        }
        guard let json else { throw HueRequestError.unexpectedResponse }
        return json
    }

    private static func succeeds(_ operation: @MainActor () async throws -> Void) async -> Bool {
        do {
            try await operation()
            return true
        } catch {
            return false
        }
    }

    func reportFailure(_ error: any Error) {
        guard let message = HueFailure.message(for: error) else { return }
        report(message: message)
    }

    private func report(_ error: HueError) {
        report(message: error.localizedDescription)
    }

    private func report(message: String) {
        guard lastError != message else { return }
        lastError = message
        errorTask?.cancel()
        errorTask = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.errorDisplay)
            guard !Task.isCancelled else { return }
            self?.lastError = nil
        }
    }
}
