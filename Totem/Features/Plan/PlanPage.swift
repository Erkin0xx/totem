import SwiftUI

/// Lumières de la maison (décision 031). Vue principale « Pièces » : une grande carte par pièce, avec son
/// interrupteur, son curseur de luminosité, ses scènes et ses lampes en tuiles. Vue « Plan » : le plan dessiné de
/// l'appartement, chaque lampe à sa place (toucher : allumer ou éteindre ; appui long : régler), et son mode
/// « Placer les lampes ». « Tout éteindre » reste dans l'en-tête, dans les deux vues.
struct PlanPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    @State private var layoutStore = LampLayoutStore()
    @State private var view = PlanPage.initialView
    @State private var isPlacing = PlanPage.startsPlacing
    @State private var placingSelection: Light.ID?
    @State private var panelLightId: Light.ID?
    @State private var selectedEntryId: PlanRoomEntry.ID?
    @State private var launcher = PlanSceneLauncher()
    @State private var allSwitchGuard = HueAllSwitchGuard()

    var body: some View {
        let hue = services.hue
        let settings = services.settings.value.hue
        let layout = layoutStore.layout
        Group {
            if isPlacing {
                placement(hue: hue, layout: layout, settings: settings)
            } else {
                PageScaffold(title: "Plan", mode: hue.mode) {
                    HStack(spacing: theme.space.grid) {
                        problem(hue)
                        PlanViewPicker(selection: $view)
                        if view == .plan { placingButton }
                        allSwitchButton(hue)
                    }
                } content: {
                    VStack(alignment: .leading, spacing: theme.space.grid) {
                        if hue.connection == .notConfigured {
                            HueNotPairedCard()
                        }
                        switch view {
                        case .rooms:
                            PlanRoomsView(launcher: launcher, panelLightId: $panelLightId,
                                          selectedEntryId: $selectedEntryId)
                        case .plan:
                            canvas(hue: hue, layout: layout, settings: settings)
                                .padding(.bottom, theme.space.section)
                        }
                    }
                    // Le bas reste libre pour la poignée du dock : rien de touchable dessous.
                    .padding(.bottom, DockMetrics.handleClearance)
                }
            }
        }
        // Le mode placement ne s'arrête qu'au retour à l'accueil, pas sous un écran ouvert par-dessus (décision 021).
        // Au retour à l'accueil, la page revient aussi à sa vue de repos : les pièces.
        .onHomeReturn {
            setPlacing(false)
            view = .rooms
            selectedEntryId = nil
        }
        .onHomeReturnOrCover { panelLightId = nil }
        .onChange(of: view) { panelLightId = nil }
        .task(id: hue.mode) {
            layoutStore.load(from: services.environment.store)
            if hue.mode == .demo {
                // Le foyer de démo d'Erki n'a que deux pièces : pas de position pour des lampes qu'il n'a pas.
                let ids = Set(hue.lights.map(\.id))
                layoutStore.seedIfEmpty(DemoHueService.planPositions.filter { ids.contains($0.hueId) })
            }
        }
        .onChange(of: hue.lights) { _, lights in
            if !lights.isEmpty { layoutStore.refreshNames(from: lights) }
        }
        #if DEBUG
        .task { await debugOpenLamp() }
        #endif
    }

    private func canvas(hue: any HueService, layout: LampLayout, settings: HueSettings) -> some View {
        PlanCanvas(
            width: settings.planWidth,
            depth: settings.planDepth,
            lights: hue.lights,
            chargerId: hue.chargerPlugId,
            layout: layout,
            isPlacing: isPlacing,
            hint: isPlacing ? nil : PlanHint.text(unplaced: layout.unplaced(hue.lights).count),
            selectedId: placingSelection,
            panelLightId: $panelLightId,
            onTap: tap,
            onMove: { light, x, y in
                layoutStore.place(light, x: x, y: y)
                placingSelection = light.id
            }
        )
    }

    /// Mode placement (maquette U12) : le plan dans un grand panneau, la liste des lampes du pont à droite.
    /// Il reste dans la page plutôt qu'en écran du routeur : un second plein écran présenté depuis une page
    /// empêcherait le routeur d'afficher Bonne nuit ou Invité par-dessus.
    private func placement(hue: any HueService, layout: LampLayout, settings: HueSettings) -> some View {
        let selected = placingSelection.flatMap { hue.light($0) }
        let selectedIsPlaced = selected.map { layout.position(of: $0.id) != nil } ?? false
        let selectedCanBlink = selected.map { LampPlacementRules.canBlink($0, chargerId: hue.chargerPlugId) } ?? false
        return PageScaffold(title: "Placer les lampes", mode: hue.mode) {
            Button("Terminer") { setPlacing(false) }
                .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
        } content: {
            HStack(alignment: .top, spacing: theme.space.gutter) {
                Card {
                    VStack(alignment: .leading, spacing: theme.space.grid) {
                        HStack(spacing: theme.space.iconGap) {
                            Image(systemName: "hand.draw")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(theme.colors.textMuted)
                                .accessibilityHidden(true)
                            Text("Glisse une lampe pour la déplacer")
                                .font(TotemFont.caption)
                                .foregroundStyle(theme.colors.textTertiary)
                                .lineLimit(1)
                        }
                        canvas(hue: hue, layout: layout, settings: settings)
                            .padding(.bottom, theme.space.section)
                        HStack(spacing: theme.space.grid) {
                            Button {
                                if let selected { blink(selected) }
                            } label: {
                                Label("Faire clignoter", systemImage: "light.beacon.max")
                            }
                            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
                            .disabled(!selectedCanBlink)
                            .accessibilityLabel(selected.map { "Faire clignoter \($0.name)" } ?? "Faire clignoter")
                            Button {
                                if let id = selected?.id {
                                    layoutStore.remove(id)
                                    placingSelection = nil
                                }
                            } label: {
                                Label("Retirer du plan", systemImage: "arrow.uturn.backward")
                            }
                            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
                            .disabled(!selectedIsPlaced)
                            .accessibilityLabel(selected.map { "Retirer \($0.name) du plan" } ?? "Retirer du plan")
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .frame(maxHeight: .infinity)
                LampPlacementList(rows: LampPlacementRules.rows(hue.lights, layout: layout), selectedId: placingSelection) { light in
                    if layout.position(of: light.id) == nil {
                        let spot = layout.freeSpot(width: settings.planWidth, depth: settings.planDepth)
                        layoutStore.place(light, x: spot.x, y: spot.y)
                    }
                    placingSelection = light.id
                    blink(light)
                }
                .frame(width: 284)
                .frame(maxHeight: .infinity)
            }
        }
    }

    /// Les prises ne clignotent pas : basculer leur relais couperait l'appareil branché.
    private func blink(_ light: Light) {
        let hue = services.hue
        guard LampPlacementRules.canBlink(light, chargerId: hue.chargerPlugId) else { return }
        let id = light.id
        hue.perform("Clignotement") { try await hue.blink(id) }
    }

    private var placingButton: some View {
        Button {
            setPlacing(true)
        } label: {
            Label("Placer les lampes", systemImage: "hand.draw")
        }
        .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        .fixedSize()
    }

    /// Commande en échec ou pont injoignable, dans l'en-tête le temps du message.
    @ViewBuilder
    private func problem(_ hue: any HueService) -> some View {
        if let message = hue.lastError ?? unreachableMessage(hue.connection) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.color(.alert, allowed: allowedTones, neutral: theme.colors.text))
                .lineLimit(1)
                .layoutPriority(-1)
        }
    }

    private func unreachableMessage(_ connection: HueConnection) -> String? {
        if case .unreachable = connection { return "Pont injoignable" }
        return nil
    }

    /// « Tout éteindre », ou « Tout allumer » quand rien n'est allumé ; grisé quand il n'y a rien à commander.
    /// Le verrou garde le libellé pendant la commande : un double toucher ne rallume pas toute la maison.
    private func allSwitchButton(_ hue: any HueService) -> some View {
        let action = allSwitchGuard.shown(HueHomeRules.allSwitch(lights: hue.lights, rooms: hue.rooms,
                                                                chargerId: hue.chargerPlugId))
        let shown = action ?? .allOff
        return Button {
            if let action { switchAll(action) }
        } label: {
            Label(shown.title, systemImage: "power")
                .lineLimit(1)
        }
        .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
        .disabled(action == nil || allSwitchGuard.isBusy)
        .fixedSize()
        .accessibilityHint(shown.accessibilityHint)
    }

    private func switchAll(_ action: HueAllSwitch) {
        let hue = services.hue
        let guarded = allSwitchGuard
        let clock = services.environment.clock
        Task {
            await guarded.run(action, clock: clock) {
                switch action {
                case .allOff: await hue.perform("Tout éteindre") { try await hue.allOff() }.value
                case .allOn: await hue.perform("Tout allumer") { try await hue.allOn() }.value
                }
            }
        }
    }

    /// En Debug, `-TotemPlanPlacing YES` ouvre le mode placement au lancement, pour les captures.
    private static var startsPlacing: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemPlanPlacing")
        #else
        false
        #endif
    }

    /// Vue au lancement : les pièces. En Debug, `-TotemPlanView plan` ouvre le plan dessiné (et `-TotemPlanPlacing
    /// YES` aussi, puisque le mode placement en part).
    private static var initialView: PlanPageView {
        #if DEBUG
        if startsPlacing { return .plan }
        return UserDefaults.standard.string(forKey: "TotemPlanView").flatMap(PlanPageView.init(rawValue:)) ?? .rooms
        #else
        .rooms
        #endif
    }

    #if DEBUG
    /// `-TotemPlanLamp demo-lampadaire` ouvre le réglage de cette lampe au lancement, `-TotemPlanRoom demo-chambre`
    /// choisit la pièce de la grande carte quand les pièces sont en liste, `-TotemPlanScene demo-jour` lance cette
    /// scène : pour les captures.
    private func debugOpenLamp() async {
        let defaults = UserDefaults.standard
        if let room = defaults.string(forKey: "TotemPlanRoom") {
            selectedEntryId = PlanRoomEntry.room(Room(id: room, name: "")).id
        }
        if let id = defaults.string(forKey: "TotemPlanScene") {
            try? await Task.sleep(for: .seconds(1))
            if let scene = services.hue.scenes.first(where: { $0.id == id }) {
                launcher.activate(scene, hue: services.hue, clock: services.environment.clock)
            }
        }
        guard let id = defaults.string(forKey: "TotemPlanLamp") else { return }
        try? await Task.sleep(for: .seconds(1.5))
        panelLightId = id
    }
    #endif

    private func setPlacing(_ value: Bool) {
        isPlacing = value
        placingSelection = nil
        panelLightId = nil
    }

    private func tap(_ light: Light) {
        if isPlacing {
            placingSelection = light.id
            return
        }
        let hue = services.hue
        // La prise du chargeur n'est commandée que par la règle de charge (décision 004) : son toucher ouvre son
        // réglage, qui le dit, au lieu de couper l'alimentation de l'iPad.
        guard light.isReachable, light.id != hue.chargerPlugId else {
            panelLightId = light.id
            return
        }
        hue.perform("Lampe \(light.name)") { try await hue.setLight(light.id, LightPatch(on: !light.isOn)) }
    }
}

/// Rectangle de l'appartement à l'échelle, avec les lampes posées dessus.
private struct PlanCanvas: View {
    @Environment(\.theme) private var theme
    let width: Double
    let depth: Double
    let lights: [Light]
    let chargerId: Light.ID?
    let layout: LampLayout
    let isPlacing: Bool
    /// Consigne sous le plan, à gauche de ses dimensions ; nil en mode placement.
    let hint: String?
    let selectedId: Light.ID?
    @Binding var panelLightId: Light.ID?
    let onTap: (Light) -> Void
    let onMove: (Light, Double, Double) -> Void

    static let inset: CGFloat = 44

    var body: some View {
        // Calculé quand la taille, les lampes ou les positions changent ; jamais pendant un glissement,
        // qui ne modifie que l'état du marqueur déplacé.
        GeometryReader { proxy in
            let scale = max(1, min((proxy.size.width - Self.inset * 2) / width, (proxy.size.height - Self.inset * 2) / depth))
            let size = CGSize(width: width * scale, height: depth * scale)
            let origin = CGPoint(x: (proxy.size.width - size.width) / 2, y: (proxy.size.height - size.height) / 2)
            ZStack(alignment: .topLeading) {
                PlanBackground(width: width, depth: depth, scale: scale, hint: hint)
                    .frame(width: size.width, height: size.height)
                    .offset(x: origin.x, y: origin.y)
                ForEach(layout.roomLabels(present: Set(lights.map(\.id)))) { label in
                    Text(label.room)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize()
                        .position(x: origin.x + clamp(label.x, to: width) * scale,
                                  y: max(origin.y + 12, origin.y + clamp(label.y, to: depth) * scale - 50))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                ForEach(layout.positions) { position in
                    // Un plan réduit dans les Réglages ne déplace pas les lampes enregistrées : on les affiche au bord.
                    let x = clamp(position.x, to: width)
                    let y = clamp(position.y, to: depth)
                    if let light = lights.first(where: { $0.id == position.hueId }) {
                        LampMarker(
                            light: light,
                            planRect: CGRect(origin: origin, size: size),
                            isPlacing: isPlacing,
                            isCharger: light.id == chargerId,
                            isSelected: isPlacing && selectedId == light.id,
                            isPanelPresented: Binding(
                                get: { panelLightId == light.id },
                                set: { if !$0, panelLightId == light.id { panelLightId = nil } }
                            ),
                            onTap: { onTap(light) },
                            onLongPress: { panelLightId = light.id },
                            onMove: { translation in
                                onMove(light, clamp(x + translation.width / scale, to: width),
                                       clamp(y + translation.height / scale, to: depth))
                            }
                        )
                        .position(x: origin.x + x * scale, y: origin.y + y * scale)
                    }
                }
            }
        }
        .coordinateSpace(.named(PlanCanvas.space))
        .clipped()
    }

    static let space = "plan-canvas"
}

private func clamp(_ value: Double, to limit: Double) -> Double {
    min(limit, max(0, value))
}

/// Fond du plan : surface, quadrillage d'un mètre, contour, dimensions. Ne dépend que de l'échelle.
private struct PlanBackground: View {
    @Environment(\.theme) private var theme
    let width: Double
    let depth: Double
    let scale: CGFloat
    let hint: String?

    var body: some View {
        Canvas { context, size in
            var grid = Path()
            var meter = 1.0
            while meter < width {
                grid.move(to: CGPoint(x: meter * scale, y: 0))
                grid.addLine(to: CGPoint(x: meter * scale, y: size.height))
                meter += 1
            }
            meter = 1
            while meter < depth {
                grid.move(to: CGPoint(x: 0, y: meter * scale))
                grid.addLine(to: CGPoint(x: size.width, y: meter * scale))
                meter += 1
            }
            context.stroke(grid, with: .color(theme.colors.border), lineWidth: 1)
        }
        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
        .overlay {
            RoundedRectangle(cornerRadius: theme.shape.controlRadius)
                .strokeBorder(theme.colors.surface3, lineWidth: 2)
        }
        .overlay(alignment: .bottomTrailing) {
            Text("\(FrenchNumber.meters(width)) × \(FrenchNumber.meters(depth)) · quadrillage d'un mètre")
                .font(TotemFont.caption)
                .foregroundStyle(theme.colors.textMuted)
                .fixedSize()
                .offset(y: 24)
        }
        .overlay(alignment: .bottomLeading) {
            if let hint {
                Label(hint, systemImage: "hand.tap")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .fixedSize()
                    .offset(y: 24)
            }
        }
        .accessibilityElement()
        .accessibilityHint(hint ?? "")
        .accessibilityLabel("Plan de l'appartement, \(FrenchNumber.meters(width)) sur \(FrenchNumber.meters(depth))")
    }
}

/// Une lampe sur le plan. Le glissement ne change que l'état local : le plan n'est pas recalculé
/// avant le relâcher.
private struct LampMarker: View {
    @Environment(\.theme) private var theme
    let light: Light
    /// Rectangle du plan dans l'espace `PlanCanvas.space`, pour arrêter le viseur à ses bords.
    let planRect: CGRect
    let isPlacing: Bool
    let isCharger: Bool
    let isSelected: Bool
    @Binding var isPanelPresented: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onMove: (CGSize) -> Void

    @State private var drag: CGSize = .zero

    static let diameter: CGFloat = 52

    var body: some View {
        VStack(spacing: 4) {
            IconCircle(systemImage: light.symbolName, fill: fill, foreground: foreground, diameter: Self.diameter,
                       glows: light.isOn && light.isReachable)
                .background {
                    if isSelected { Crosshair(planRect: planRect) }
                }
                .overlay {
                    if isSelected || isPlacing {
                        Circle()
                            .strokeBorder(isSelected ? theme.colors.primary : theme.colors.textMuted.opacity(0.6),
                                          style: StrokeStyle(lineWidth: 2, dash: isSelected ? [] : [4, 4]))
                            .padding(-4)
                    }
                }
            Text(light.name)
                .font(TotemFont.caption)
                .foregroundStyle(light.isOn || isSelected ? theme.colors.text : theme.colors.tileOffText)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 96)
        }
        .frame(minWidth: 72, minHeight: 72)
        .contentShape(Rectangle())
        .offset(drag)
        .highPriorityGesture(isPlacing ? placingGesture : nil)
        .onTapGesture { if !isPlacing { onTap() } }
        .onLongPressGesture(minimumDuration: 0.45) { if !isPlacing { onLongPress() } }
        .popover(isPresented: $isPanelPresented, arrowEdge: .leading) {
            LampControlPanel(lightId: light.id)
                .presentationBackground(theme.colors.elevated)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(light.accessibilitySummary)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isPlacing ? "Actions pour déplacer la lampe" : hint)
        .accessibilityAction { onTap() }
        .accessibilityAction(named: "Régler") { onLongPress() }
        .accessibilityActions {
            if isPlacing {
                Button("Déplacer vers la gauche") { onMove(CGSize(width: -24, height: 0)) }
                Button("Déplacer vers la droite") { onMove(CGSize(width: 24, height: 0)) }
                Button("Déplacer vers le haut") { onMove(CGSize(width: 0, height: -24)) }
                Button("Déplacer vers le bas") { onMove(CGSize(width: 0, height: 24)) }
            }
        }
    }

    private var placingGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in drag = value.translation }
            .onEnded { value in
                drag = .zero
                if hypot(value.translation.width, value.translation.height) < 4 {
                    onTap()
                } else {
                    onMove(value.translation)
                }
            }
    }

    private var hint: String {
        if isCharger || !light.isReachable { return "Ouvre le réglage" }
        return light.isOn ? "Toucher pour éteindre" : "Toucher pour allumer"
    }

    /// Lampe en cours de placement : sa couleur Hue même éteinte, pour la reconnaître sur le plan.
    private var selectedHex: String? {
        isSelected ? (light.colorHex ?? LampPlacementRules.warmWhiteHex) : nil
    }

    private var fill: Color {
        if let selectedHex, let color = Color(hexString: selectedHex) { return color }
        guard light.isReachable else { return theme.colors.tileOff }
        guard light.isOn else { return theme.colors.tileOffIcon }
        return Color(hexString: light.colorHex) ?? theme.colors.primary
    }

    private var foreground: Color {
        if let selectedHex { return theme.ink(for: selectedHex) }
        guard light.isReachable else { return theme.colors.warning }
        guard light.isOn else { return theme.colors.tileOffText }
        return light.colorHex.map { theme.ink(for: $0) } ?? theme.colors.primaryText
    }
}

/// Viseur de la lampe en cours : deux traits pointillés blancs à 50 % qui traversent le plan, arrêtés à ses bords.
/// Le cadre est relu dans l'espace du plan, glissement compris : le viseur suit le doigt.
private struct Crosshair: View {
    @Environment(\.theme) private var theme
    let planRect: CGRect

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(PlanCanvas.space))
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let plan = planRect.offsetBy(dx: -frame.minX, dy: -frame.minY)
            Path { path in
                path.move(to: CGPoint(x: plan.minX, y: center.y))
                path.addLine(to: CGPoint(x: plan.maxX, y: center.y))
                path.move(to: CGPoint(x: center.x, y: plan.minY))
                path.addLine(to: CGPoint(x: center.x, y: plan.maxY))
            }
            .stroke(theme.colors.text.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
