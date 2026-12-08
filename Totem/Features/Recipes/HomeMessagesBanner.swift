import SwiftUI

/// Messages visibles maintenant, sur l'accueil. Le plus récent d'abord ; les suivants sont
/// signalés par un compteur pour ne pas pousser la grille de l'accueil. Un mot arrivé depuis moins
/// de 15 minutes est mis en avant (alerte discrète, sans son : il peut arriver la nuit).
struct HomeMessagesBanner: View {
    static let maxHeight: CGFloat = 60

    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let messages = services.supabase.messages.visibleMessages
        if let message = messages.first {
            TimelineView(.everyMinute) { context in
                banner(message, count: messages.count, isNew: SharingRules.isNew(message, at: context.date))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText(messages, isNew: SharingRules.isNew(message, at: context.date)))
            }
        }
    }

    private func banner(_ message: Message, count: Int, isNew: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: isNew ? "envelope.badge.fill" : "text.bubble.fill")
                .foregroundStyle(theme.colors.accent)
                .accessibilityHidden(true)
            if isNew {
                Text("Nouveau")
                    .font(TotemFont.badge)
                    .foregroundStyle(theme.colors.primaryText)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(theme.colors.accent, in: Capsule())
            }
            Text(message.text)
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.text)
                .lineLimit(2)
                .truncationMode(.tail)
            if let author = message.author {
                Text(author)
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            Spacer(minLength: 0)
            if count > 1 {
                Text("+\(count - 1)")
                    .font(TotemFont.captionBold)
                    .foregroundStyle(theme.colors.textMuted)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(theme.colors.surface2, in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Deux lignes au plus : un mot de 280 caractères ne pousse pas la grille de l'accueil.
        .frame(minHeight: 44, maxHeight: Self.maxHeight)
        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
        .overlay {
            if isNew {
                RoundedRectangle(cornerRadius: theme.shape.controlRadius)
                    .strokeBorder(theme.colors.accent, lineWidth: 2)
            }
        }
    }

    private func accessibilityText(_ messages: [Message], isNew: Bool) -> String {
        let texts = messages.map { message in
            message.author.map { "\($0) : \(message.text)" } ?? message.text
        }
        let head = messages.count == 1 ? "Message. " : "\(messages.count) messages. "
        return (isNew ? "Nouveau. " : "") + head + texts.joined(separator: ". ")
    }
}
