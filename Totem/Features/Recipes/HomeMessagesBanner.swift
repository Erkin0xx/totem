import SwiftUI

/// Messages visibles maintenant, sur l'accueil. Le plus récent d'abord ; les suivants sont
/// signalés par un compteur pour ne pas pousser la grille de l'accueil.
struct HomeMessagesBanner: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let messages = services.supabase.messages.visibleMessages
        if let message = messages.first {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble.fill")
                    .foregroundStyle(theme.colors.accent)
                    .accessibilityHidden(true)
                Text(message.text)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                if let author = message.author {
                    Text(author)
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if messages.count > 1 {
                    Text("+\(messages.count - 1)")
                        .font(TotemFont.captionBold)
                        .foregroundStyle(theme.colors.textMuted)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(theme.colors.surface2, in: Capsule())
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(messages))
        }
    }

    private func accessibilityText(_ messages: [Message]) -> String {
        let texts = messages.map { message in
            message.author.map { "\($0) : \(message.text)" } ?? message.text
        }
        return (messages.count == 1 ? "Message. " : "\(messages.count) messages. ") + texts.joined(separator: ". ")
    }
}
