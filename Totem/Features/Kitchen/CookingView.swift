import SwiftUI

/// Provisoire (socle) : une étape à la fois, toucher pour avancer. Le lot Supabase et cuisine ajoute les minuteurs.
struct CookingView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipeId: Recipe.ID
    @State private var stepIndex = 0

    var body: some View {
        let recipe = services.supabase.recipes.recipes.first { $0.id == recipeId }
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text(recipe?.title ?? "Recette introuvable")
                    .font(TotemFont.pageTitle)
                    .foregroundStyle(theme.colors.text)
                Spacer()
                Button("Fermer") { services.router.dismiss() }
                    .buttonStyle(SurfaceButtonStyle())
            }
            if let recipe, !recipe.steps.isEmpty {
                let step = recipe.steps[min(stepIndex, recipe.steps.count - 1)]
                Text("Étape \(min(stepIndex, recipe.steps.count - 1) + 1) sur \(recipe.steps.count)")
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.textMuted)
                Text(step.text)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(theme.colors.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { stepIndex = min(stepIndex + 1, recipe.steps.count - 1) }
            }
        }
        .padding(theme.space.screen)
    }
}
