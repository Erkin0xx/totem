import SwiftUI

/// Provisoire (socle) : messages visibles maintenant. Le lot Supabase et cuisine la remplace.
struct HomeMessagesBanner: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        if let message = services.supabase.messages.visibleMessages.first {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble.fill")
                    .foregroundStyle(theme.colors.accent)
                Text(message.text)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
        }
    }
}
