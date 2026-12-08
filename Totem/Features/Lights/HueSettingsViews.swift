import SwiftUI

/// Pont Hue : recherche, adresse, appairage guidé, état, réappairage.
struct HueBridgeSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var hostText = ""
    @State private var candidates: [BridgeCandidate] = []
    @State private var isSearching = false
    @State private var searched = false
    @State private var pairing = PairingState.idle
    @State private var pairingTask: Task<Void, Never>?
    @State private var confirmForget = false

    enum PairingState: Equatable {
        case idle
        case waiting(since: Date)
        case done
        case failed(String)
    }

    var body: some View {
        let hue = services.hue
        let isPaired = hue.mode == .live && hue.connection != .notConfigured
        Form {
            if hue.mode == .demo {
                Section {
                    Text("Les lumières tournent en démo : le pont est simulé. Passe en réel pour relier le vrai pont.")
                    Button("Passer les lumières en réel") {
                        Task { await services.setMode(.live, for: .hue) }
                    }
                }
            }

            Section("État") {
                LabeledContent("Pont", value: connectionText(hue.connection, mode: hue.mode))
                LabeledContent("Adresse", value: services.settings.value.hue.bridgeHost ?? "Aucune")
                if case .unreachable(let message) = hue.connection {
                    Text(message).foregroundStyle(theme.colors.warning)
                }
                if hue.connection == .connected {
                    LabeledContent("Lampes", value: "\(hue.lights.count)")
                    LabeledContent("Pièces", value: "\(hue.rooms.count)")
                }
            }

            Section {
                Button {
                    search()
                } label: {
                    Label(isSearching ? "Recherche en cours…" : "Chercher le pont sur le réseau", systemImage: "magnifyingglass")
                }
                .disabled(isSearching)
                ForEach(candidates) { candidate in
                    Button {
                        hostText = candidate.host
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.name)
                                Text(candidate.host).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if HueHost.normalize(hostText) == candidate.host {
                                Image(systemName: "checkmark").foregroundStyle(theme.colors.accent)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
                if searched, !isSearching, candidates.isEmpty {
                    Text("Aucun pont trouvé. Saisis son adresse IP ci-dessous.").foregroundStyle(.secondary)
                }
                TextField("Adresse IP du pont, par exemple 192.168.1.20", text: $hostText)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
            } header: {
                Text("Trouver le pont")
            } footer: {
                Text("Totem cherche le pont par Bonjour sur le Wi-Fi de la maison. Sinon, l'adresse se lit dans l'app Hue : Réglages, Ponts Hue, bouton i.")
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Appuie sur le gros bouton rond au centre du pont Hue.")
                    Text("2. Dans les 30 secondes, touche « \(isPaired ? "Réappairer" : "Relier le pont") ».")
                }
                .padding(.vertical, 4)
                Button(isPaired ? "Réappairer" : "Relier le pont") {
                    startPairing()
                }
                .disabled(HueHost.normalize(hostText) == nil || isWaiting || hue.mode == .demo)
                pairingStatus
            } header: {
                Text("Appairage")
            } footer: {
                Text("La clé du pont et l'empreinte de son certificat sont rangées dans le trousseau de l'iPad. Totem refuse ensuite tout appareil qui présenterait un autre certificat.")
            }

            if isPaired {
                Section {
                    Button("Oublier le pont", role: .destructive) { confirmForget = true }
                } footer: {
                    Text("Efface la clé et l'empreinte du certificat. Il faudra appuyer de nouveau sur le bouton du pont.")
                }
            }
        }
        .confirmationDialog("Oublier le pont Hue ?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Oublier le pont", role: .destructive) {
                services.hue.unpair()
                pairing = .idle
            }
        }
        .onHomeReturnOrCover { confirmForget = false }
        .onAppear {
            if hostText.isEmpty { hostText = services.settings.value.hue.bridgeHost ?? "" }
        }
        .onDisappear {
            pairingTask?.cancel()
        }
    }

    private var isWaiting: Bool {
        if case .waiting = pairing { return true }
        return false
    }

    @ViewBuilder
    private var pairingStatus: some View {
        switch pairing {
        case .idle:
            EmptyView()
        case .waiting(let since):
            // Une seconde par seconde, seulement pendant l'attente du bouton.
            TimelineView(.periodic(from: since, by: 1)) { context in
                let remaining = max(0, Int(LiveHueService.pairingWindow - context.date.timeIntervalSince(since)))
                Label("En attente du bouton du pont… \(remaining) s", systemImage: "hand.point.up.left")
                    .monospacedDigit()
            }
        case .done:
            Label("Pont relié.", systemImage: "checkmark.circle.fill").foregroundStyle(theme.colors.positive)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(theme.colors.danger)
        }
    }

    private func connectionText(_ connection: HueConnection, mode: ServiceMode) -> String {
        if mode == .demo { return "Démo" }
        switch connection {
        case .notConfigured: return "Non relié"
        case .connecting: return "Connexion…"
        case .connected: return "Relié"
        case .unreachable: return "Injoignable"
        }
    }

    private func search() {
        isSearching = true
        Task {
            let found = await services.hue.discoverBridges()
            candidates = found
            searched = true
            isSearching = false
            if HueHost.normalize(hostText) == nil, let first = found.first {
                hostText = first.host
            }
        }
    }

    private func startPairing() {
        guard let host = HueHost.normalize(hostText) else {
            pairing = .failed(HueError.invalidHost.localizedDescription)
            return
        }
        pairing = .waiting(since: Date())
        let hue = services.hue
        pairingTask?.cancel()
        pairingTask = Task {
            do {
                try await hue.pair(host: host)
                pairing = .done
            } catch is CancellationError {
                pairing = .idle
            } catch {
                pairing = .failed(error.localizedDescription)
            }
        }
    }
}

/// Pièces et scènes de l'accueil, lampe de la cuisine, prise du chargeur, dimensions du plan.
struct RoomsScenesSettingsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        let hue = services.hue
        let chosenRooms = settings.value.hue.homeRoomIds.compactMap { id in hue.rooms.first { $0.id == id } }
        let otherRooms = hue.rooms.filter { !settings.value.hue.homeRoomIds.contains($0.id) }
        let chosenScenes = settings.value.hue.homeSceneIds.compactMap { id in hue.scenes.first { $0.id == id } }
        let otherScenes = hue.scenes.filter { !settings.value.hue.homeSceneIds.contains($0.id) }

        Form {
            Section {
                if chosenRooms.isEmpty {
                    Text("Aucune pièce choisie : l'accueil les montre toutes.").foregroundStyle(.secondary)
                }
                ForEach(chosenRooms) { room in
                    Text(room.name).frame(minHeight: 44)
                }
                .onMove { settings.value.hue.homeRoomIds.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { settings.value.hue.homeRoomIds.remove(atOffsets: $0) }
            } header: {
                Text("Pièces sur l'accueil")
            } footer: {
                Text("Touche « Modifier » pour changer l'ordre ou retirer une pièce.")
            }
            if !otherRooms.isEmpty {
                Section("Autres pièces") {
                    ForEach(otherRooms) { room in
                        Button {
                            settings.value.hue.homeRoomIds.append(room.id)
                        } label: {
                            Label(room.name, systemImage: "plus.circle").frame(minHeight: 44)
                        }
                    }
                }
            }

            Section {
                if chosenScenes.isEmpty {
                    Text("Aucune scène choisie : l'accueil les montre toutes.").foregroundStyle(.secondary)
                }
                ForEach(chosenScenes) { scene in
                    sceneRow(scene).frame(minHeight: 44)
                }
                .onMove { settings.value.hue.homeSceneIds.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { settings.value.hue.homeSceneIds.remove(atOffsets: $0) }
            } header: {
                Text("Scènes sur l'accueil")
            }
            if !otherScenes.isEmpty {
                Section("Autres scènes") {
                    ForEach(otherScenes) { scene in
                        Button {
                            settings.value.hue.homeSceneIds.append(scene.id)
                        } label: {
                            Label { sceneRow(scene) } icon: { Image(systemName: "plus.circle") }
                                .frame(minHeight: 44)
                        }
                    }
                }
            }

            Section {
                Picker("Lampe de la cuisine", selection: $settings.value.hue.kitchenLightId) {
                    Text("Aucune").tag(String?.none)
                    ForEach(hue.lights) { light in
                        Text(lightLabel(light)).tag(String?.some(light.id))
                    }
                }
                Picker("Prise du chargeur", selection: $settings.value.hue.chargerPlugId) {
                    Text("Aucune").tag(String?.none)
                    ForEach(hue.lights.sorted { !$0.supportsDimming && $1.supportsDimming }) { light in
                        Text(lightLabel(light)).tag(String?.some(light.id))
                    }
                }
            } header: {
                Text("Lampes particulières")
            } footer: {
                Text("La lampe de la cuisine clignote à la fin d'un minuteur. La prise du chargeur alimente l'iPad : « Tout éteindre » la laisse allumée.")
            }

            Section {
                Stepper(value: $settings.value.hue.planWidth, in: HueSettings.planSizeRange, step: 0.5) {
                    LabeledContent("Largeur", value: FrenchNumber.meters(settings.value.hue.planWidth))
                }
                Stepper(value: $settings.value.hue.planDepth, in: HueSettings.planSizeRange, step: 0.5) {
                    LabeledContent("Profondeur", value: FrenchNumber.meters(settings.value.hue.planDepth))
                }
            } header: {
                Text("Plan de l'appartement")
            } footer: {
                Text("Rectangle qui contient l'appartement, mesuré depuis le coin de l'entrée. Les lampes se placent sur la page Plan.")
            }
        }
        .toolbar { EditButton() }
    }

    private func sceneRow(_ scene: HueScene) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(scene.name)
            if let room = scene.roomName {
                Text(room).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func lightLabel(_ light: Light) -> String {
        light.roomName.map { "\(light.name) (\($0))" } ?? light.name
    }
}
