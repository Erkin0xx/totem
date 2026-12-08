import SwiftUI

/// Liste de courses : ajout manuel, cocher, supprimer, vider les cochés, envoyer vers l'iPhone.
struct ShoppingListCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var label = ""
    @State private var quantity = ""
    @State private var feedback: String?
    @State private var feedbackTask: Task<Void, Never>?
    @FocusState private var focusedField: Field?

    private enum Field { case label, quantity }

    var body: some View {
        let recipes = services.supabase.recipes
        let items = recipes.shoppingItems
        let remaining = items.filter { !$0.checked }.count
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Courses") {
                    Text(remaining == 0 ? "Rien à acheter" : "\(remaining) à acheter")
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.textMuted)
                }
                addRow
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(items) { item in
                            ShoppingRow(item: item, recipeTitle: recipes.recipes.first { $0.id == item.recipeId }?.title) { error in
                                show(error.localizedDescription)
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: .infinity)
                if let feedback {
                    Text(feedback)
                        .font(TotemFont.bodyBold)
                        .foregroundStyle(theme.colors.textMuted)
                }
                HStack(spacing: 8) {
                    Button {
                        Task { await clearChecked() }
                    } label: {
                        // Étroit : le picto des cochés remplace « les cochés », sans couper le texte.
                        ViewThatFits(in: .horizontal) {
                            Text("Vider les cochés").fixedSize()
                            Label("Vider", systemImage: "checkmark.circle").fixedSize()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
                    .disabled(!items.contains(where: \.checked))
                    .accessibilityLabel("Vider les articles cochés")
                    Button {
                        Task { await sendToPhone() }
                    } label: {
                        Label("iPhone", systemImage: "iphone.and.arrow.forward")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
                    .disabled(remaining == 0)
                    .accessibilityLabel("Envoyer la liste vers l'iPhone")
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var addRow: some View {
        HStack(spacing: 8) {
            TextField("Article", text: $label)
                .focused($focusedField, equals: .label)
                .submitLabel(.next)
                .onSubmit { focusedField = .quantity }
            TextField("Qté", text: $quantity)
                .focused($focusedField, equals: .quantity)
                .submitLabel(.done)
                .onSubmit { Task { await add() } }
                .frame(width: 64)
            Button {
                Task { await add() }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.colors.primaryText)
                    .frame(width: 44, height: 44)
                    .background(theme.colors.primary, in: Circle())
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(label.nonEmptyTrimmed == nil)
            .accessibilityLabel("Ajouter l'article")
        }
        .textFieldStyle(.plain)
        .font(TotemFont.body)
        .foregroundStyle(theme.colors.text)
        .padding(.leading, 14)
        .frame(minHeight: 60)
        .background(theme.colors.surface2, in: .rect(cornerRadius: theme.shape.controlRadius))
    }

    private func add() async {
        do {
            try await services.supabase.recipes.addShoppingItem(label: label, quantity: quantity)
            label = ""
            quantity = ""
            focusedField = .label
        } catch {
            show(error.localizedDescription)
        }
    }

    private func clearChecked() async {
        do {
            try await services.supabase.recipes.clearCheckedItems()
        } catch {
            show(error.localizedDescription)
        }
    }

    private func sendToPhone() async {
        guard let body = ShoppingListBuilder.notificationBody(services.supabase.recipes.shoppingItems) else { return }
        do {
            try await services.notifier.send(PushMessage(title: "Liste de courses", body: body, tags: ["shopping_cart"]))
            show("Liste envoyée vers l'iPhone.")
        } catch {
            show(error.localizedDescription)
        }
    }

    private func show(_ text: String) {
        feedback = text
        feedbackTask?.cancel()
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            feedback = nil
        }
    }
}

private struct ShoppingRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let item: ShoppingItem
    let recipeTitle: String?
    let onError: (any Error) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button {
                Task {
                    do {
                        try await services.supabase.recipes.setChecked(item.id, !item.checked)
                    } catch {
                        onError(error)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24))
                        .foregroundStyle(item.checked ? theme.colors.positive : theme.colors.textMuted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.label)
                            .font(TotemFont.tileName)
                            .strikethrough(item.checked)
                            .foregroundStyle(item.checked ? theme.colors.textMuted : theme.colors.text)
                            .lineLimit(1)
                        if let detail {
                            Text(detail)
                                .font(TotemFont.caption)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([item.label, detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(item.checked ? "Coché" : "À acheter")
            .accessibilityHint("Toucher deux fois pour cocher ou décocher")
            Button {
                Task {
                    do {
                        try await services.supabase.recipes.deleteShoppingItem(item.id)
                    } catch {
                        onError(error)
                    }
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 17))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Supprimer \(item.label)")
        }
        .padding(.leading, 8)
    }

    private var detail: String? {
        SharingRules.shoppingDetail(item, recipeTitle: recipeTitle)
    }
}
