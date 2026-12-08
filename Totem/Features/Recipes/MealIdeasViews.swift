import SwiftUI

/// Idées repas de Claude : en attente d'abord, puis les dernières réponses.
struct MealIdeaList: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let ideas: [MealIdea]
    let selectedId: MealIdea.ID?
    let select: (MealIdea.ID) -> Void

    var body: some View {
        let format = FrenchFormat(time: services.environment.time)
        let now = services.environment.clock.now
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(ideas) { idea in
                    let isSelected = idea.id == selectedId
                    Button {
                        select(idea.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(idea.title)
                                .font(TotemFont.tileName)
                                .foregroundStyle(idea.status == .proposed ? theme.colors.text : theme.colors.textMuted)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(subtitle(idea, format: format, now: now))
                                .font(TotemFont.status)
                                .foregroundStyle(idea.status == .proposed ? theme.colors.warning : theme.colors.textMuted)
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

    private func subtitle(_ idea: MealIdea, format: FrenchFormat, now: Date) -> String {
        let kcal = idea.kcalPerServing.map { ", \(NutritionFormat.kcal($0))" } ?? ""
        switch idea.status {
        case .proposed: return "À décider, \(format.relativeDay(idea.createdAt, now: now).lowercased())\(kcal)"
        case .accepted, .rejected: return "\(idea.status.label), \(format.relativeDay(idea.respondedAt ?? idea.createdAt, now: now).lowercased())"
        }
    }
}

/// Détail d'une idée : accepter (courses, et recette si Claude l'a écrite) ou refuser avec une raison
/// facultative choisie en un toucher.
struct MealIdeaCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let idea: MealIdea
    @State private var createRecipe = true
    @State private var isRejecting = false
    @State private var choice: MealRejectionChoice?
    @State private var ingredient: String?
    @State private var isWorking = false
    @State private var feedback: String?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text(idea.title)
                    .font(TotemFont.pageTitle)
                    .foregroundStyle(theme.colors.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(infoLine)
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let description = idea.description {
                    Text(description)
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(3)
                }
                switch idea.status {
                case .proposed:
                    if isRejecting { rejectionPanel } else { decisionPanel }
                case .accepted, .rejected:
                    answeredNote
                }
                if let feedback {
                    Text(feedback)
                        .font(TotemFont.bodyBold)
                        .foregroundStyle(theme.colors.textMuted)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if !isRejecting {
                    CardLabel("Ingrédients")
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(idea.ingredients.enumerated()), id: \.offset) { _, item in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(item.name)
                                        .font(TotemFont.body)
                                        .foregroundStyle(theme.colors.text)
                                    Spacer(minLength: 8)
                                    if let quantity = item.quantity {
                                        Text(quantity)
                                            .font(TotemFont.body)
                                            .foregroundStyle(theme.colors.textMuted)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                            if idea.ingredients.isEmpty {
                                Text("Aucun ingrédient indiqué.")
                                    .font(TotemFont.body)
                                    .foregroundStyle(theme.colors.textMuted)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    private var infoLine: String {
        var parts = [KitchenFormat.count(idea.servings, "personne")]
        if let calories = RecipeCalories.resolve(perServing: idea.kcalPerServing, total: nil, servings: idea.servings) {
            parts.append(calories.text)
        }
        return parts.joined(separator: " · ")
    }

    private var decisionPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if idea.canCreateRecipe {
                Toggle(isOn: $createRecipe) {
                    Text("Ajouter aussi la recette (\(KitchenFormat.count(idea.steps.count, "étape")))")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.text)
                }
                .toggleStyle(TotemSwitchStyle())
            } else {
                Text("Claude n'a pas encore écrit la recette : seules les courses seront ajoutées.")
                    .font(TotemFont.caption)
                    .foregroundStyle(theme.colors.textMuted)
            }
            HStack(spacing: 10) {
                Button {
                    Task { await accept() }
                } label: {
                    Label("Accepter", systemImage: "checkmark")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(minHeight: 60))
                .accessibilityLabel("Accepter \(idea.title) et ajouter les ingrédients aux courses")
                Button {
                    choice = nil
                    ingredient = nil
                    isRejecting = true
                } label: {
                    Label("Refuser", systemImage: "xmark")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
            }
            .disabled(isWorking)
        }
    }

    private var rejectionPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardLabel("Pourquoi ? (facultatif)")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(MealRejectionChoice.allCases) { option in
                    chip(option.label, isSelected: choice == option) {
                        choice = choice == option ? nil : option
                        ingredient = nil
                    }
                }
            }
            if choice == .dislikeIngredient {
                CardLabel("Lequel ?")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(idea.ingredients.enumerated()), id: \.offset) { _, item in
                            chip(item.name, isSelected: ingredient == item.name) { ingredient = item.name }
                                .fixedSize()
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            HStack(spacing: 10) {
                Button("Annuler") { isRejecting = false }
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: 60))
                Button {
                    Task { await reject() }
                } label: {
                    Text(choice == nil ? "Refuser sans raison" : "Refuser")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(minHeight: 60))
                .disabled(isWorking || (choice == .dislikeIngredient && ingredient == nil))
            }
        }
    }

    private func chip(_ text: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(TotemFont.bodyBold)
                .foregroundStyle(isSelected ? theme.colors.primaryText : theme.colors.text)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(isSelected ? theme.colors.primary : theme.colors.surface2,
                            in: .rect(cornerRadius: theme.shape.controlRadius))
                .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var answeredNote: some View {
        let text: String = switch idea.status {
        case .accepted: idea.recipeId == nil ? "Acceptée : ingrédients ajoutés aux courses." : "Acceptée : recette ajoutée et ingrédients aux courses."
        case .rejected: idea.rejectionReason.map { "Refusée : \($0)." } ?? "Refusée."
        case .proposed: ""
        }
        return Text(text)
            .font(TotemFont.bodyBold)
            .foregroundStyle(idea.status == .accepted ? theme.colors.positive : theme.colors.textMuted)
    }

    private func accept() async {
        isWorking = true
        defer { isWorking = false }
        do {
            feedback = try await services.supabase.recipes.acceptMealIdea(idea.id, createRecipe: createRecipe && idea.canCreateRecipe)
        } catch {
            feedback = error.localizedDescription
        }
    }

    private func reject() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await services.supabase.recipes.rejectMealIdea(idea.id, choice: choice, ingredient: ingredient)
            isRejecting = false
            feedback = choice == nil ? "Idée refusée." : "Idée refusée : Claude en tiendra compte."
        } catch {
            feedback = error.localizedDescription
        }
    }
}
