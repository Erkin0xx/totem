import SwiftUI

/// Liste de courses : ajout manuel, cocher, supprimer, vider les cochés, envoyer vers l'iPhone.
/// Le bouton d'agrandissement ouvre la même liste en plein écran (`ShoppingScreen`).
struct ShoppingListCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var feedback = ShoppingFeedback()

    var body: some View {
        let recipes = services.supabase.recipes
        let items = recipes.shoppingItems
        let actions = ShoppingListActions(services: services, feedback: feedback)
        // Les actions sont en haut, comme dans Rappels : le bas de la carte passe sous le dock quand il est montré.
        Card(padding: theme.space.cardPaddingCompact) {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                SectionTitle(title: "Courses") {
                    HStack(spacing: 0) {
                        RoundIconButton(systemImage: "iphone.and.arrow.forward", label: "Envoyer la liste vers l'iPhone",
                                        kind: .secondary, diameter: 44) {
                            Task { await actions.sendToPhone() }
                        }
                        .disabled(ShoppingListSummary.remainingCount(items) == 0)
                        RoundIconButton(systemImage: "arrow.up.left.and.arrow.down.right",
                                        label: "Ouvrir les courses en plein écran", kind: .secondary, diameter: 44) {
                            services.router.present(.shopping)
                        }
                    }
                    // Zones tactiles de 60 pt qui débordent sur la marge de la carte ; les ronds de 44 pt restent
                    // à 16 pt du bord, comme le texte.
                    .padding(.vertical, -8)
                    .padding(.trailing, -8)
                }
                ShoppingAddRow(onError: feedback.show)
                HStack(spacing: theme.space.iconGap) {
                    Text([ShoppingListSummary.remainingText(items), ShoppingListSummary.checkedText(items)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if items.contains(where: \.checked) {
                        Button("Vider") {
                            Task { await actions.clearChecked() }
                        }
                        .font(TotemFont.bodyStrong)
                        .foregroundStyle(theme.colors.text)
                        .frame(minWidth: theme.space.minTouchFloor, minHeight: theme.space.minTouchFloor)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Vider les articles cochés")
                    }
                }
                .frame(minHeight: theme.space.minTouchFloor)
                if let message = feedback.message {
                    Text(message)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            ShoppingRow(item: item, recipeTitle: recipes.recipes.first { $0.id == item.recipeId }?.title,
                                        onError: feedback.show)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// Message bref sous la liste (erreur, liste envoyée), effacé après quelques secondes.
@MainActor
@Observable
final class ShoppingFeedback {
    private(set) var message: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    func show(_ error: any Error) {
        show(error.localizedDescription)
    }

    func show(_ text: String) {
        message = text
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}

/// Actions communes à la carte et à l'écran plein écran.
@MainActor
struct ShoppingListActions {
    let services: AppServices
    let feedback: ShoppingFeedback

    func clearChecked() async {
        do {
            try await services.supabase.recipes.clearCheckedItems()
        } catch {
            feedback.show(error)
        }
    }

    func sendToPhone() async {
        guard let body = ShoppingListBuilder.notificationBody(services.supabase.recipes.shoppingItems) else { return }
        do {
            try await services.notifier.send(PushMessage(title: "Liste de courses", body: body, tags: ["shopping_cart"]))
            feedback.show("Liste envoyée vers l'iPhone.")
        } catch {
            feedback.show(error)
        }
    }
}

/// Saisie d'un article : nom, quantité, bouton d'ajout.
struct ShoppingAddRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var label = ""
    @State private var isAdding = false
    @State private var quantity = ""
    @FocusState private var focusedField: Field?
    let onError: @MainActor (any Error) -> Void

    private enum Field { case label, quantity }

    var body: some View {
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
            RoundIconButton(systemImage: "plus", label: "Ajouter l'article", kind: .primary, diameter: 44) {
                Task { await add() }
            }
            .disabled(label.nonEmptyTrimmed == nil || isAdding)
        }
        .textFieldStyle(.plain)
        .font(TotemFont.body)
        .foregroundStyle(theme.colors.text)
        .padding(.leading, 16)
        .frame(minHeight: theme.space.minTouch)
        .background(theme.materials.control, in: .rect(cornerRadius: theme.shape.controlRadius, style: .continuous))
    }

    private func add() async {
        guard !isAdding, label.nonEmptyTrimmed != nil else { return }
        isAdding = true
        defer { isAdding = false }
        do {
            try await services.supabase.recipes.addShoppingItem(label: label, quantity: quantity)
            label = ""
            quantity = ""
            focusedField = .label
        } catch {
            onError(error)
        }
    }
}

/// Article de la liste : case ronde, nom et quantité, étiquettes (recette, auteur), suppression.
struct ShoppingRow: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let item: ShoppingItem
    let recipeTitle: String?
    let onError: @MainActor (any Error) -> Void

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
                HStack(spacing: theme.space.grid) {
                    CheckCircle(isOn: item.checked)
                    VStack(alignment: .leading, spacing: 4) {
                        name
                        let tags = ShoppingListSummary.tags(item, recipeTitle: recipeTitle)
                        if !tags.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(tags, id: \.self) { TagCapsule(text: $0) }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: theme.space.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([item.label, SharingRules.shoppingDetail(item, recipeTitle: recipeTitle)]
                .compactMap { $0 }.joined(separator: ", "))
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
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Supprimer \(item.label)")
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.colors.separator).frame(height: 0.5)
        }
    }

    /// Nom en blanc, quantité en gris à sa suite ; un article coché passe en gris barré.
    private var name: some View {
        var text = Text(item.label)
            .foregroundStyle(item.checked ? theme.colors.textMuted : theme.colors.text)
            .strikethrough(item.checked)
        if let quantity = item.quantity?.nonEmptyTrimmed {
            text = text + Text("  \(quantity)").foregroundStyle(theme.colors.textMuted)
        }
        return text
            .font(TotemFont.body)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}
