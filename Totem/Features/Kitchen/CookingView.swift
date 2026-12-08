import SwiftUI

/// Mode cuisine : une étape à la fois en très gros caractères. Toucher n'importe où sur l'étape
/// passe à la suivante ; « Précédente » revient en arrière ; une étape avec une durée propose
/// son minuteur. Les minuteurs en cours restent visibles en bas.
struct CookingView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let recipeId: Recipe.ID
    @State private var stepIndex = 0

    var body: some View {
        let recipe = services.supabase.recipes.recipes.first { $0.id == recipeId }
        VStack(alignment: .leading, spacing: 20) {
            header(recipe)
            if let recipe, !recipe.steps.isEmpty {
                let index = min(stepIndex, recipe.steps.count - 1)
                stepArea(recipe, index: index)
                controls(recipe, index: index)
            } else {
                Text("Cette recette n'est plus disponible.")
                    .font(TotemFont.sectionTitle)
                    .foregroundStyle(theme.colors.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            timersStrip
        }
        .padding(theme.space.screen)
        // La télé suit l'étape affichée ici (vue `ExternalDisplayView`).
        .onChange(of: stepIndex, initial: true) { _, index in
            services.externalDisplay.cookingStep = CookingStep(recipeId: recipeId, index: index)
        }
        .onDisappear {
            if services.externalDisplay.cookingStep?.recipeId == recipeId { services.externalDisplay.cookingStep = nil }
        }
    }

    private func header(_ recipe: Recipe?) -> some View {
        HStack(spacing: 16) {
            Button {
                services.router.dismiss()
            } label: {
                Label("Fermer", systemImage: "xmark")
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: 60))
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe?.title ?? "Recette introuvable")
                    .font(TotemFont.pageTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(1)
                if let recipe {
                    Text([KitchenFormat.count(recipe.servings, "personne"), recipe.calories?.text].compactMap { $0 }.joined(separator: " · "))
                        .font(TotemFont.status)
                        .foregroundStyle(theme.colors.textMuted)
                }
            }
            Spacer()
            if let recipe, !recipe.steps.isEmpty {
                Text("Étape \(min(stepIndex, recipe.steps.count - 1) + 1) sur \(recipe.steps.count)")
                    .font(TotemFont.pillValue)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
    }

    private func stepArea(_ recipe: Recipe, index: Int) -> some View {
        let isLast = index == recipe.steps.count - 1
        return VStack(alignment: .leading, spacing: 16) {
            ProgressCapsule(fraction: Double(index + 1) / Double(recipe.steps.count))
            Text(recipe.steps[index].text)
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(theme.colors.text)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(isLast ? "Dernière étape. Bon appétit !" : "Toucher pour passer à l'étape suivante")
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.textMuted)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            stepIndex = min(index + 1, recipe.steps.count - 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Étape \(index + 1) sur \(recipe.steps.count). \(recipe.steps[index].text)")
        .accessibilityHint(isLast ? "Dernière étape" : "Toucher deux fois pour l'étape suivante")
        .accessibilityAddTraits(.isButton)
    }

    private func controls(_ recipe: Recipe, index: Int) -> some View {
        let step = recipe.steps[index]
        return HStack(spacing: 12) {
            Button {
                stepIndex = max(0, index - 1)
            } label: {
                Label("Précédente", systemImage: "chevron.left")
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: 60))
            .disabled(index == 0)
            .opacity(index == 0 ? 0.4 : 1)
            Spacer()
            if let duration = step.durationSec {
                Button {
                    services.kitchenTimers.start(name: "\(recipe.title), étape \(index + 1)", duration: TimeInterval(duration))
                } label: {
                    Label("Minuteur \(KitchenFormat.duration(TimeInterval(duration)))", systemImage: "timer")
                }
                .buttonStyle(PrimaryButtonStyle(minHeight: 60))
                .accessibilityLabel("Lancer un minuteur de \(KitchenFormat.duration(TimeInterval(duration))) pour cette étape")
            }
            Spacer()
            Button {
                stepIndex = min(index + 1, recipe.steps.count - 1)
            } label: {
                Label("Suivante", systemImage: "chevron.right")
                    .labelStyle(TrailingIconLabelStyle())
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: 60))
            .disabled(index == recipe.steps.count - 1)
            .opacity(index == recipe.steps.count - 1 ? 0.4 : 1)
        }
    }

    private var timersStrip: some View {
        KitchenTimersTimeline { timers, now in
            if !timers.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(timers) { timer in
                            KitchenTimerChip(timer: timer, now: now)
                                .frame(width: 300)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.title
            configuration.icon
        }
    }
}
