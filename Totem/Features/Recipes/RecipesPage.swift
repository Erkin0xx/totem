import SwiftUI

/// Page 4 : recettes envoyées par Claude (du plus récent au plus ancien), recette choisie,
/// minuteurs et liste de courses.
struct RecipesPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selectedId: Recipe.ID?

    var body: some View {
        let recipes = services.supabase.recipes
        let selected = recipes.recipes.first { $0.id == selectedId } ?? recipes.recipes.first
        PageScaffold(title: "Recettes", mode: recipes.mode) {
            HStack(alignment: .top, spacing: theme.space.column) {
                VStack(spacing: 16) {
                    RecipeList(recipes: recipes.recipes, selectedId: selected?.id) { selectedId = $0 }
                    KitchenTimersCard()
                }
                .frame(width: 270)
                Group {
                    if let selected {
                        RecipeDetailCard(recipe: selected)
                    } else {
                        RecipesEmptyState(health: recipes.health)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                ShoppingListCard()
                    .frame(width: 310)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

private struct RecipeList: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipes: [Recipe]
    let selectedId: Recipe.ID?
    let select: (Recipe.ID) -> Void

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(recipes) { recipe in
                    let isSelected = recipe.id == selectedId
                    Button {
                        select(recipe.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(recipe.title)
                                .font(TotemFont.tileName)
                                .foregroundStyle(theme.colors.text)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(format.relativeDay(recipe.createdAt, now: now)), \(recipe.servings) pers., \(KitchenFormat.count(recipe.steps.count, "étape"))")
                                .font(TotemFont.status)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                        .background(isSelected ? theme.colors.surface2 : theme.colors.surface,
                                    in: .rect(cornerRadius: theme.shape.controlRadius))
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: theme.shape.controlRadius)
                                    .strokeBorder(theme.colors.primary, lineWidth: 2)
                            }
                        }
                        .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
    }
}

private struct RecipeDetailCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipe: Recipe
    @State private var feedback: String?
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text(recipe.title)
                    .font(TotemFont.pageTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text("\(KitchenFormat.count(recipe.servings, "personne")), \(KitchenFormat.count(recipe.steps.count, "étape"))\(totalDuration)")
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                HStack(spacing: 10) {
                    Button {
                        services.router.present(.cooking(recipe.id))
                    } label: {
                        Label("Cuisiner", systemImage: "frying.pan")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle(minHeight: 60))
                    .accessibilityLabel("Ouvrir le mode cuisine pour \(recipe.title)")
                    Button {
                        Task { await addToShoppingList() }
                    } label: {
                        Label("Courses", systemImage: "cart.badge.plus")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
                    .accessibilityLabel("Ajouter les ingrédients de \(recipe.title) à la liste de courses")
                }
                if let feedback {
                    Text(feedback)
                        .font(TotemFont.bodyBold)
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                CardLabel("Ingrédients")
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, ingredient in
                            HStack(alignment: .firstTextBaseline) {
                                Text(ingredient.name)
                                    .font(TotemFont.body)
                                    .foregroundStyle(theme.colors.text)
                                Spacer(minLength: 8)
                                if let quantity = ingredient.quantity?.nonEmptyTrimmed {
                                    Text(quantity)
                                        .font(TotemFont.body)
                                        .foregroundStyle(theme.colors.textMuted)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if recipe.ingredients.isEmpty {
                            Text("Aucun ingrédient indiqué.")
                                .font(TotemFont.body)
                                .foregroundStyle(theme.colors.textMuted)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    private var totalDuration: String {
        let total = recipe.steps.compactMap(\.durationSec).reduce(0, +)
        return total > 0 ? ", \(KitchenFormat.duration(TimeInterval(total))) minutées" : ""
    }

    private func addToShoppingList() async {
        let recipes = services.supabase.recipes
        let plan = ShoppingListBuilder.plan(for: recipe, existing: recipes.shoppingItems)
        do {
            try await recipes.generateShoppingList(from: recipe)
            show(plan.summary)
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

private struct RecipesEmptyState: View {
    @Environment(\.theme) private var theme
    let health: ServiceHealth

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "book.closed")
                    .font(.system(size: 36))
                    .foregroundStyle(theme.colors.textMuted)
                Text("Aucune recette pour l'instant")
                    .font(TotemFont.sectionTitle)
                    .foregroundStyle(theme.colors.text)
                Text(health.message ?? "Demande une recette à Claude : elle apparaîtra ici dès qu'il l'aura écrite.")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }
}
