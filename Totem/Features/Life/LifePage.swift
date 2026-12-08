import SwiftUI

/// Page Quotidien (V2) : travail, vie administrative, partage, rapports et sorties. Chaque lot y ajoute ses cartes.
struct LifePage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Quotidien") {
            ScrollView(.vertical) {
                VStack(spacing: theme.space.section) {
                    LifeAdminCards()
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
}
