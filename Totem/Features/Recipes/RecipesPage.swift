import SwiftUI

/// Provisoire (socle) : recettes et liste de courses. Le lot Supabase et cuisine la remplace.
struct RecipesPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let recipes = services.supabase.recipes
        PageScaffold(title: "Recettes", mode: recipes.mode) {
            HStack(alignment: .top, spacing: theme.space.column) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(recipes.recipes) { recipe in
                        Button {
                            services.router.present(.cooking(recipe.id))
                        } label: {
                            Card {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(recipe.title)
                                        .font(TotemFont.sectionTitle)
                                        .foregroundStyle(theme.colors.text)
                                    Text("\(recipe.servings) personnes, \(recipe.steps.count) étapes")
                                        .font(TotemFont.status)
                                        .foregroundStyle(theme.colors.textMuted)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Courses")
                        ForEach(recipes.shoppingItems) { item in
                            Text(item.label)
                                .font(TotemFont.body)
                                .strikethrough(item.checked)
                                .foregroundStyle(item.checked ? theme.colors.textMuted : theme.colors.text)
                        }
                    }
                }
                .frame(width: HomeLayout.rightColumnWidth)
            }
        }
    }
}
