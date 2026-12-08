import SwiftUI

/// Page Quotidien (V2) : travail, vie administrative, partage, rapports et sorties.
/// Grille de cartes à trois colonnes ; chaque lot ajoute ses cartes en une ligne ci-dessous.
struct LifePage: View {
    @Environment(\.theme) private var theme

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: 3)

    var body: some View {
        PageScaffold(title: "Quotidien") {
            ScrollView(.vertical) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    LifeWorkCards()
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
}
