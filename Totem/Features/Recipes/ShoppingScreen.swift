import SwiftUI

/// Courses en plein écran (maquette U7) : la liste cochable à gauche, l'ajout à droite.
/// La colonne des colis de la maquette n'a pas de source dans Totem : elle n'est pas reprise.
struct ShoppingScreen: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var feedback = ShoppingFeedback()

    var body: some View {
        let recipes = services.supabase.recipes
        let items = recipes.shoppingItems
        let actions = ShoppingListActions(services: services, feedback: feedback)
        FullScreenScaffold {
            FullScreenHeader(title: "Courses") {
                BackPill(title: "Recettes") { services.router.dismiss(.shopping) }
            } trailing: {
                Button {
                    Task { await actions.sendToPhone() }
                } label: {
                    FittingLabel("Envoyer sur l'iPhone", systemImage: "iphone.and.arrow.forward")
                }
                .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                .disabled(ShoppingListSummary.remainingCount(items) == 0)
            }
        } content: {
            HStack(alignment: .top, spacing: theme.space.gutter) {
                listCard(items, recipes: recipes.recipes, actions: actions)
                    .frame(width: 580)
                VStack(spacing: theme.space.gutter) {
                    Card {
                        VStack(alignment: .leading, spacing: theme.space.grid) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(theme.colors.textMuted)
                                .accessibilityLabel("Ajouter un article")
                                .accessibilityAddTraits(.isHeader)
                            ShoppingAddRow(onError: feedback.show)
                        }
                    }
                    if !recipes.recipes.isEmpty {
                        RecipeIngredientsCard(recipes: Array(recipes.recipes.prefix(3)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    private func listCard(_ items: [ShoppingItem], recipes: [Recipe], actions: ShoppingListActions) -> some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(spacing: theme.space.iconGap) {
                    Image(systemName: "cart")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityHidden(true)
                    Text(ShoppingListSummary.remainingText(items))
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.text)
                    if let checked = ShoppingListSummary.checkedText(items) {
                        Text(checked)
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    Spacer(minLength: 0)
                    DemoBadgeIfNeeded(mode: services.supabase.recipes.mode)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if items.isEmpty {
                    Text("Liste vide")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // Carte vitrée immobile : la liste peut y défiler sans recalculer le flou.
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { item in
                                ShoppingRow(item: item, recipeTitle: recipes.first { $0.id == item.recipeId }?.title,
                                            onError: feedback.show)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: .infinity)
                }
                if let message = feedback.message {
                    Text(message)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    Task { await actions.clearChecked() }
                } label: {
                    Label("Vider les cochés", systemImage: "checkmark.circle")
                }
                .buttonStyle(SurfaceButtonStyle(minHeight: theme.space.minTouch))
                .disabled(!items.contains(where: \.checked))
                .accessibilityLabel("Vider les articles cochés")
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }
}

/// Dernières recettes : un toucher ajoute leurs ingrédients manquants à la liste. Le message s'affiche
/// sous les recettes, près du bouton touché.
private struct RecipeIngredientsCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipes: [Recipe]
    @State private var feedback = ShoppingFeedback()
    /// Recette en cours d'ajout : un double toucher ne doit pas ajouter deux fois ses ingrédients,
    /// la liste n'étant relue qu'après la réponse de Supabase.
    @State private var addingId: Recipe.ID?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityLabel("Depuis une recette")
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(recipes) { recipe in
                        HStack(spacing: theme.space.grid) {
                            Text(recipe.title)
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.text)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RoundIconButton(systemImage: "cart.badge.plus",
                                            label: "Ajouter les ingrédients de \(recipe.title)",
                                            kind: .secondary, diameter: 44) {
                                Task { await add(recipe) }
                            }
                            .disabled(addingId != nil)
                        }
                        .overlay(alignment: .bottom) {
                            if recipe.id != recipes.last?.id {
                                Rectangle().fill(theme.colors.separator).frame(height: 0.5)
                            }
                        }
                    }
                }
                if let message = feedback.message {
                    Text(message)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func add(_ recipe: Recipe) async {
        guard addingId == nil else { return }
        addingId = recipe.id
        defer { addingId = nil }
        let service = services.supabase.recipes
        let plan = ShoppingListBuilder.plan(for: recipe, existing: service.shoppingItems)
        do {
            try await service.generateShoppingList(from: recipe)
            feedback.show(plan.summary)
        } catch {
            feedback.show(error)
        }
    }
}
