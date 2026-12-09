import SwiftUI

/// Page 4 : recettes envoyées par Claude (du plus récent au plus ancien), recette choisie,
/// minuteurs et liste de courses. Le filtre de l'en-tête montre aussi les favorites et les idées repas.
struct RecipesPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var selectedId: Recipe.ID?
    @State private var selectedIdeaId: MealIdea.ID?
    @State private var filter = RecipeFilter.all

    var body: some View {
        let recipes = services.supabase.recipes
        let shown = RecipeListRules.filtered(recipes.recipes, filter)
        let selected = shown.first { $0.id == selectedId } ?? shown.first
        let ideas = recipes.mealIdeas
        let selectedIdea = ideas.first { $0.id == selectedIdeaId } ?? ideas.first
        PageScaffold(title: "Recettes", mode: recipes.mode) {
            RecipeFilterBar(filter: $filter, pendingIdeas: MealIdeaRules.pendingCount(ideas))
        } content: {
            HStack(alignment: .top, spacing: theme.space.gutter) {
                VStack(spacing: theme.space.gutter) {
                    if filter == .ideas {
                        MealIdeaList(ideas: ideas, selectedId: selectedIdea?.id) { selectedIdeaId = $0 }
                    } else {
                        RecipeList(recipes: shown, selectedId: selected?.id) { selectedId = $0 }
                    }
                    KitchenTimersCard()
                }
                .frame(width: 270)
                Group {
                    if filter == .ideas {
                        if let selectedIdea {
                            MealIdeaCard(idea: selectedIdea)
                                .id(selectedIdea.id)
                        } else {
                            RecipesEmptyState(health: recipes.health, filter: filter)
                        }
                    } else if let selected {
                        RecipeDetailCard(recipe: selected)
                    } else {
                        RecipesEmptyState(health: recipes.health, filter: filter)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                ShoppingListCard()
                    .frame(width: 310)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            // Page sans défilement : le bas des trois colonnes s'arrête au-dessus de la poignée du dock.
            .padding(.bottom, DockMetrics.handleClearance)
        }
    }
}

/// Toutes, Favorites, Idées repas (avec le nombre d'idées en attente).
private struct RecipeFilterBar: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    @Binding var filter: RecipeFilter
    let pendingIdeas: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(RecipeFilter.allCases) { option in
                let isSelected = option == filter
                Button {
                    filter = option
                } label: {
                    HStack(spacing: 6) {
                        Text(option.label)
                        if option == .ideas, pendingIdeas > 0 {
                            Text("\(pendingIdeas)")
                                .font(TotemFont.badge.monospacedDigit())
                                .foregroundStyle(theme.colors.primaryText)
                                .frame(minWidth: 20, minHeight: 20)
                                .background(theme.colors.warning, in: Capsule())
                        }
                    }
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(isSelected ? theme.colors.primaryText : theme.colors.text)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(theme.colors.primary)
                                .matchedGeometryEffect(id: "selection", in: selection)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option == .ideas && pendingIdeas > 0 ? "\(option.label), \(pendingIdeas) en attente" : option.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.colors.surface, in: Capsule())
        // Sur le fond de la page, pas sur du verre : la pastille blanche glisse vers le filtre choisi.
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: filter)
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
            LazyVStack(spacing: theme.space.iconGap) {
                ForEach(recipes) { recipe in
                    let isSelected = recipe.id == selectedId
                    Button {
                        select(recipe.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(recipe.title)
                                    .font(TotemFont.tileName)
                                    .foregroundStyle(theme.colors.text)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if recipe.isFavorite {
                                    Spacer(minLength: 0)
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(theme.colors.warning)
                                        .accessibilityLabel("Favorite")
                                }
                            }
                            Text("\(format.relativeDay(recipe.createdAt, now: now)), \(recipe.servings) pers., \(KitchenFormat.count(recipe.steps.count, "étape"))")
                                .font(TotemFont.status)
                                .foregroundStyle(theme.colors.textMuted)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                    }
                    .buttonStyle(TileButtonStyle(fill: isSelected ? theme.colors.surface2 : theme.colors.surface,
                                                 isSelected: isSelected))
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
    @State private var isAdding = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.space.grid) {
                HStack(alignment: .top, spacing: theme.space.iconGap) {
                    Text(recipe.title)
                        .font(TotemFont.pageTitle)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    // Zone tactile de 60 pt qui déborde sur la marge de la carte sans grandir l'en-tête.
                    FavoriteButton(recipe: recipe) { show($0) }
                        .padding(.vertical, -18)
                        .padding(.trailing, -14)
                }
                Text("\(KitchenFormat.count(recipe.servings, "personne")), \(KitchenFormat.count(recipe.steps.count, "étape"))\(totalDuration)")
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                RecipeCaloriesLine(recipe: recipe)
                HStack(spacing: 10) {
                    Button {
                        services.router.present(.cooking(recipe.id))
                    } label: {
                        FittingLabel("Cuisiner", systemImage: "frying.pan")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle(minHeight: 60))
                    .accessibilityLabel("Ouvrir le mode cuisine pour \(recipe.title)")
                    Button {
                        Task { await addToShoppingList() }
                    } label: {
                        FittingLabel("Courses", systemImage: "cart.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
                    .disabled(isAdding)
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
        // Sur la carte, pas sur la ligne des calories : celle-ci n'existe pas quand rien n'est à afficher.
        .refreshesHealth(on: .recipes)
    }

    private var totalDuration: String {
        let total = recipe.steps.compactMap(\.durationSec).reduce(0, +)
        return total > 0 ? ", \(KitchenFormat.duration(TimeInterval(total))) minutées" : ""
    }

    /// Le plan est calculé avant la réponse de Supabase : un second toucher pendant l'envoi ajouterait tout deux fois.
    private func addToShoppingList() async {
        guard !isAdding else { return }
        isAdding = true
        defer { isAdding = false }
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

/// Étoile : garde la recette dans les favorites, à l'abri de toute purge.
private struct FavoriteButton: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipe: Recipe
    let onError: (String) -> Void

    var body: some View {
        Button {
            Task {
                do {
                    try await services.supabase.recipes.setFavorite(recipe.id, !recipe.isFavorite)
                } catch {
                    onError(error.localizedDescription)
                }
            }
        } label: {
            Image(systemName: recipe.isFavorite ? "star.fill" : "star")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(recipe.isFavorite ? theme.colors.warning : theme.colors.textMuted)
                .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recipe.isFavorite ? "Retirer \(recipe.title) des favorites" : "Ajouter \(recipe.title) aux favorites")
        .accessibilityAddTraits(recipe.isFavorite ? .isSelected : [])
    }
}

/// Calories de Claude et, hors mode Invité, le total consommé du jour lu dans Santé (Yazio). La
/// relecture de Santé est posée par le conteneur (`refreshesHealth`).
struct RecipeCaloriesLine: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipe: Recipe

    var body: some View {
        let consumed = HealthPolicy.isShown(isGuest: services.modes.isActive(.guest))
            ? services.health.summary?.today(now: services.environment.clock.now, time: services.environment.time)?.consumedKcal
            : nil
        if recipe.calories != nil || consumed != nil {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "flame")
                    .font(.system(size: 13, weight: .semibold))
                // Pas de réduction de taille sur des chiffres : dans une colonne étroite, le texte passe à la ligne.
                VStack(alignment: .leading, spacing: 2) {
                    if let calories = recipe.calories {
                        ViewThatFits(in: .horizontal) {
                            Text(calories.text)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(calories.perServingText)
                                Text(calories.totalText)
                            }
                        }
                    }
                    if let consumed {
                        Text("Déjà \(HealthFormat.kcal(consumed)) consommées aujourd'hui")
                    }
                }
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(TotemFont.status)
            .foregroundStyle(theme.colors.textMuted)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct RecipesEmptyState: View {
    @Environment(\.theme) private var theme
    let health: ServiceHealth
    let filter: RecipeFilter

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 36))
                    .foregroundStyle(theme.colors.textMuted)
                Text(title)
                    .font(TotemFont.sectionTitle)
                    .foregroundStyle(theme.colors.text)
                Text(health.message ?? hint)
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }

    private var icon: String {
        switch filter {
        case .all: "book.closed"
        case .favorites: "star"
        case .ideas: "lightbulb"
        }
    }

    private var title: String {
        switch filter {
        case .all: "Aucune recette pour l'instant"
        case .favorites: "Aucune favorite"
        case .ideas: "Aucune idée repas"
        }
    }

    private var hint: String {
        switch filter {
        case .all: "Demande une recette à Claude : elle apparaîtra ici dès qu'il l'aura écrite."
        case .favorites: "Touche l'étoile d'une recette pour la garder ici : une favorite n'est jamais effacée."
        case .ideas: "Demande à Claude des idées de repas : il tient compte de tes goûts et de tes refus."
        }
    }
}
