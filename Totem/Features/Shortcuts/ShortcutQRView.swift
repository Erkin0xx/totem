import SwiftUI

/// QR code d'un raccourci en plein écran, ouvert depuis Réglages, iPhone, Raccourcis, comme celui du Wi-Fi :
/// on le vise avec l'appareil photo d'un iPhone pour ouvrir la page d'import de Raccourcis. Les flèches passent
/// d'un raccourci renseigné à l'autre sans revenir à la liste.
struct ShortcutQRView: View {
    @Environment(\.theme) private var theme
    let shortcuts: [IPhoneShortcut]
    @Binding var selection: IPhoneShortcut.ID?

    var body: some View {
        let index = shortcuts.firstIndex { $0.id == selection }
        ZStack(alignment: .topTrailing) {
            if let index, let link = shortcuts[index].link {
                content(shortcuts[index], link: link, index: index)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            RoundIconButton(systemImage: "xmark", label: "Fermer") { selection = nil }
                .padding(.top, 16)
                .padding(.trailing, 16)
        }
        .accessibilityAction(.escape) { selection = nil }
    }

    private func content(_ shortcut: IPhoneShortcut, link: URL, index: Int) -> some View {
        HStack(spacing: 56) {
            QRCodeView(payload: link.absoluteString, side: 440, label: "QR code du raccourci \(shortcut.name)")
            VStack(alignment: .leading, spacing: 20) {
                Text(shortcut.name)
                    .font(TotemFont.value)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
                Text(shortcut.summary)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Vise le code avec l'appareil photo de l'iPhone, puis touche « Ajouter le raccourci ».")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if shortcuts.count > 1 {
                    HStack(spacing: 12) {
                        RoundIconButton(systemImage: "chevron.left", label: "Raccourci précédent", kind: .secondary) {
                            selection = shortcuts[(index + shortcuts.count - 1) % shortcuts.count].id
                        }
                        Text("\(index + 1) sur \(shortcuts.count)")
                            .font(TotemFont.body.monospacedDigit())
                            .foregroundStyle(theme.colors.textMuted)
                        RoundIconButton(systemImage: "chevron.right", label: "Raccourci suivant", kind: .secondary) {
                            selection = shortcuts[(index + 1) % shortcuts.count].id
                        }
                    }
                    .padding(.top, 12)
                }
            }
            .frame(width: 380, alignment: .leading)
        }
    }
}
