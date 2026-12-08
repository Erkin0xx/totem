import SwiftUI

/// Page Quotidien (V2) : travail, vie administrative, partage, rapports et sorties. Chaque lot y ajoute ses cartes.
struct LifePage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Quotidien") {
            ScrollView(.vertical) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: theme.space.column) {
                    LifeAdminCards()
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: theme.space.column, alignment: .top), count: 2)
    }
}
