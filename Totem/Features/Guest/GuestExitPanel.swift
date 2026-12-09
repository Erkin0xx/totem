import SwiftUI

/// Réglages réduits du mode Invité : la seule chose que l'engrenage ouvre, « Quitter le mode invité » avec le
/// clavier du code à 4 chiffres. Fenêtre opaque sur un voile, fermée d'un toucher à côté.
/// Le mode ne s'ouvre pas sans code ; la confirmation simple ne sert que si le code a disparu du trousseau
/// pendant le mode, pour ne jamais enfermer l'écran.
struct GuestExitPanel: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var code = ""
    @State private var message: String?
    @State private var isChecking = false

    static let keySide: CGFloat = 72

    var body: some View {
        let handler = GuestModeHandler.current(services)
        let shape = RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
        ZStack {
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityElement()
                .accessibilityLabel("Fermer")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { close() }
            VStack(spacing: theme.space.section) {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityHidden(true)
                    Text("Quitter le mode invité")
                        .font(TotemFont.title)
                        .foregroundStyle(theme.colors.text)
                        .accessibilityAddTraits(.isHeader)
                }
                if let handler, handler.requiresCode {
                    codeEntry(handler)
                } else {
                    HStack(spacing: theme.space.grid) {
                        Button("Annuler", action: close)
                            .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
                        Button("Quitter") { Task { await submit(handler) } }
                            .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                    }
                }
            }
            .padding(32)
            .frame(width: 400)
            .background(theme.colors.elevated, in: shape)
            .overlay { shape.strokeBorder(theme.colors.border, lineWidth: 1).allowsHitTesting(false) }
            .contentShape(shape)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { close() }
        }
        .ignoresSafeArea()
    }

    private var dots: some View {
        HStack(spacing: theme.space.group) {
            ForEach(0..<GuestRules.exitCodeLength, id: \.self) { index in
                Circle()
                    .fill(index < code.count ? theme.colors.text : theme.materials.controlPressed)
                    .frame(width: 16, height: 16)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(code.count) chiffres saisis sur \(GuestRules.exitCodeLength)")
    }

    /// Pendant l'attente après trop d'erreurs, les touches sont grisées et le décompte se met à jour chaque
    /// seconde ; hors attente, rien ne se redessine tout seul.
    @ViewBuilder
    private func codeEntry(_ handler: GuestModeHandler) -> some View {
        if handler.exitGuard.lockRemaining(at: services.environment.clock.now) > 0 {
            TimelineView(.periodic(from: .now, by: 1)) { _ in codeEntryContent(handler) }
        } else {
            codeEntryContent(handler)
        }
    }

    private func codeEntryContent(_ handler: GuestModeHandler) -> some View {
        let remaining = Int(handler.exitGuard.lockRemaining(at: services.environment.clock.now).rounded(.up))
        let isLocked = remaining > 0
        return VStack(spacing: theme.space.section) {
            VStack(spacing: theme.space.grid) {
                dots
                Text(isLocked ? "Trop d'essais. Réessaie dans \(remaining) s." : (message ?? "Code à 4 chiffres"))
                    .font(TotemFont.body.monospacedDigit())
                    .foregroundStyle(isLocked || message != nil ? theme.colors.warning : theme.colors.textMuted)
                    .frame(height: 22)
            }
            keypad(isLocked: isLocked, handler: handler)
        }
    }

    private func keypad(isLocked: Bool, handler: GuestModeHandler) -> some View {
        let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]]
        return Grid(horizontalSpacing: 24, verticalSpacing: theme.space.grid) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digit in
                        digitKey(digit, isLocked: isLocked, handler: handler)
                    }
                }
            }
            GridRow {
                Button("Annuler", action: close)
                    .font(TotemFont.bodyStrong)
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: Self.keySide, height: Self.keySide)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                digitKey("0", isLocked: isLocked, handler: handler)
                Button {
                    if !code.isEmpty { code.removeLast() }
                } label: {
                    Image(systemName: "delete.left")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(width: Self.keySide, height: Self.keySide)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isLocked)
                .accessibilityLabel("Effacer le dernier chiffre")
            }
        }
    }

    private func digitKey(_ digit: String, isLocked: Bool, handler: GuestModeHandler) -> some View {
        Button(digit) { type(digit, handler: handler) }
            .buttonStyle(KeypadKeyStyle(side: Self.keySide))
            .disabled(isChecking || isLocked)
    }

    private func type(_ digit: String, handler: GuestModeHandler) {
        guard code.count < GuestRules.exitCodeLength else { return }
        code.append(digit)
        if code.count == GuestRules.exitCodeLength {
            Task { await submit(handler) }
        }
    }

    private func submit(_ handler: GuestModeHandler?) async {
        guard let handler else {
            do {
                try await services.modes.deactivate(.guest)
            } catch {
                Log.app.error("Mode Invité non quitté : \(error.localizedDescription, privacy: .public)")
            }
            return
        }
        isChecking = true
        defer { isChecking = false }
        let outcome = await handler.attemptExit(code: code)
        code = ""
        switch outcome {
        case .accepted:
            close()
        case .rejected(let remaining):
            message = remaining == 1 ? "Code faux. Encore 1 essai." : "Code faux. Encore \(remaining) essais."
        case .locked:
            message = nil
        }
    }
}

/// Touche du clavier : rond de 72 pt en aplat blanc à 10 %, chiffre de 34 pt. La pression change le remplissage,
/// sans échelle ni animation.
private struct KeypadKeyStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let side: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TotemFont.value)
            .foregroundStyle(isEnabled ? theme.colors.text : Color.white.opacity(0.35))
            .frame(width: side, height: side)
            .background(configuration.isPressed ? theme.materials.controlPressed : theme.materials.control,
                        in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(isEnabled ? 0.14 : 0.06), lineWidth: 1))
            .contentShape(Circle())
    }
}
