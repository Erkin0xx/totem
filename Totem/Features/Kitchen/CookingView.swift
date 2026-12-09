import SwiftUI

/// Mode cuisine : une étape à la fois en très gros caractères. Toucher n'importe où sur l'étape
/// passe à la suivante ; « Précédente » revient en arrière ; une étape avec une durée propose
/// son minuteur. Les minuteurs en cours restent visibles en bas.
struct CookingView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let recipeId: Recipe.ID
    @State private var stepIndex = 0
    /// Sens du dernier changement d'étape : la nouvelle arrive de la droite en avançant, de la gauche en reculant.
    @State private var isForward = true

    var body: some View {
        let recipe = services.supabase.recipes.recipes.first { $0.id == recipeId }
        VStack(alignment: .leading, spacing: theme.space.section) {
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
        #if DEBUG
        // `-TotemCookingWalk YES` : avance de deux étapes puis recule d'une, toutes les 2 s, pour filmer les
        // transitions dans le simulateur sans toucher scripté.
        .task {
            guard UserDefaults.standard.bool(forKey: "TotemCookingWalk"),
                  let recipe = services.supabase.recipes.recipes.first(where: { $0.id == recipeId }) else { return }
            for delta in [1, 1, -1] {
                try? await Task.sleep(for: .seconds(2))
                go(to: stepIndex + delta, in: recipe)
            }
        }
        #endif
    }

    private func header(_ recipe: Recipe?) -> some View {
        HStack(spacing: 16) {
            // Ouvert depuis la page Recettes, qui reste dessous : le retour la nomme, comme celui des Courses.
            BackPill(title: "Recettes") { services.router.dismiss(.cooking(recipeId)) }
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
                    .contentTransition(.numericText())
            }
        }
    }

    private func stepArea(_ recipe: Recipe, index: Int) -> some View {
        let isLast = index == recipe.steps.count - 1
        return VStack(alignment: .leading, spacing: theme.space.gutter) {
            ProgressCapsule(fraction: Double(index + 1) / Double(recipe.steps.count))
            // Le ZStack porte le cadre : pendant la transition, l'ancienne et la nouvelle étape se superposent au
            // lieu de se partager la hauteur, et le texte ne saute pas.
            ZStack(alignment: .topLeading) {
                // La plus grande taille de l'échelle, lisible depuis le plan de travail ; une étape longue se réduit.
                Text(recipe.steps[index].text)
                    .font(theme.typography.display)
                    .tracking(theme.typography.displayTracking)
                    .foregroundStyle(theme.colors.text)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .id(index)
                    .transition(stepTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(isLast ? "Dernière étape. Bon appétit !" : "Toucher pour passer à l'étape suivante")
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.textMuted)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            go(to: index + 1, in: recipe)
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
                go(to: index - 1, in: recipe)
            } label: {
                Label("Précédente", systemImage: "chevron.left")
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: 60))
            .disabled(index == 0)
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
                go(to: index + 1, in: recipe)
            } label: {
                Label("Suivante", systemImage: "chevron.right")
                    .labelStyle(TrailingIconLabelStyle())
            }
            .buttonStyle(SurfaceButtonStyle(minHeight: 60))
            .disabled(index == recipe.steps.count - 1)
        }
    }

    /// L'étape suivante glisse depuis la droite, la précédente depuis la gauche, l'ancienne s'efface (sans verre
    /// dessous : fond de l'écran) ; fondu seul avec « Réduire les animations ».
    private var stepTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        // L'ancienne étape s'efface vite, pour que les deux textes ne se lisent pas l'un sur l'autre.
        return .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                           removal: .opacity.animation(.easeOut(duration: 0.12)))
    }

    private func go(to index: Int, in recipe: Recipe) {
        let target = min(max(0, index), recipe.steps.count - 1)
        guard target != stepIndex else { return }
        isForward = target > stepIndex
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.3)) {
            stepIndex = target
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
