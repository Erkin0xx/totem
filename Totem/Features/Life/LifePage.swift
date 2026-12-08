import SwiftUI

/// Page Quotidien (V2) : une grille par lot, empilées (travail sur trois colonnes, vie administrative sur deux,
/// puis les dates importantes, les rapports, mails et sorties).
struct LifePage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        PageScaffold(title: "Quotidien") {
            FlatGlassScrollView {
                VStack(spacing: theme.space.section) {
                    // `Grid` plutôt qu'une grille paresseuse : celle-ci gardait la hauteur de rangée mesurée avant le
                    // chargement des ponts, et la carte débordait sur les abonnements.
                    Grid(alignment: .topLeading, horizontalSpacing: theme.space.column) {
                        GridRow { LifeWorkCards() }
                    }
                    LifeAdminCards()
                    ImportantDatesLifeCard()
                    LifeReportCards()
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
}
