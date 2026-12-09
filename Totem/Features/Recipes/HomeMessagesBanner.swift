import SwiftUI

/// Messages visibles maintenant, sur l'accueil : le plus récent sur deux lignes au plus, les suivants annoncés
/// par un compteur pour ne pas pousser la grille. Un toucher ouvre la feuille qui les montre en entier. Un mot
/// arrivé depuis moins de 15 minutes porte un point blanc et un liseré (alerte discrète, sans son : il peut
/// arriver la nuit).
struct HomeMessagesBanner: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var showsAll = false

    var body: some View {
        let messages = services.supabase.messages.visibleMessages
        if let message = messages.first {
            TimelineView(.everyMinute) { context in
                let isNew = SharingRules.isNew(message, at: context.date)
                Button { showsAll = true } label: {
                    banner(message, count: messages.count, isNew: isNew)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText(messages, isNew: isNew))
                .accessibilityHint("Ouvre les messages en entier")
            }
            .sheet(isPresented: $showsAll) {
                HomeMessagesSheet()
                    .environment(services)
                    .environment(\.theme, theme)
                    .presentationBackground(theme.colors.elevated)
            }
            .onHomeReturnOrCover { showsAll = false }
        }
    }

    private func banner(_ message: Message, count: Int, isNew: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
        return Card(padding: theme.space.cardPaddingCompact) {
            HStack(alignment: .top, spacing: theme.space.grid) {
                Image(systemName: "envelope.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .overlay(alignment: .topTrailing) {
                        if isNew {
                            Circle()
                                .fill(theme.colors.text)
                                .frame(width: 8, height: 8)
                                .offset(x: 4, y: -4)
                        }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.text)
                        .font(TotemFont.bodyStrong)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let author = message.author {
                        Text(author)
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if count > 1 {
                    Text(HomeHeaderRules.foldedText(count - 1))
                        .font(TotemFont.caption.monospacedDigit())
                        .foregroundStyle(theme.colors.text)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(theme.materials.control, in: Capsule())
                }
            }
        }
        .overlay {
            if isNew {
                shape.strokeBorder(theme.colors.text, lineWidth: 2).allowsHitTesting(false)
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

/// Les messages visibles en entier, du plus récent au plus ancien.
private struct HomeMessagesSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let messages = services.supabase.messages.visibleMessages
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        VStack(alignment: .leading, spacing: theme.space.section) {
            HStack {
                Text("Messages")
                    .font(TotemFont.title)
                    .foregroundStyle(theme.colors.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Fermer") { dismiss() }
                    .buttonStyle(SurfaceButtonStyle())
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: theme.space.section) {
                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(message.text)
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(detail(message, now: now, format: format))
                                .font(TotemFont.caption)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(theme.space.screen)
        .onChange(of: messages.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private func detail(_ message: Message, now: Date, format: FrenchFormat) -> String {
        let when = "\(format.relativeDay(message.createdAt, now: now)) à \(format.clock(message.createdAt))"
        return message.author.map { "\($0), \(when.lowercased())" } ?? when
    }
}
