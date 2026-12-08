import SwiftUI

/// Page Quotidien (V2) : une grille par lot, empilées (travail sur trois colonnes, vie administrative sur deux,
/// puis les dates importantes, les rapports, mails et sorties).
struct LifePage: View {
    @Environment(\.theme) private var theme

    private var workColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: theme.space.column, alignment: .top), count: 3)
    }

    var body: some View {
        PageScaffold(title: "Quotidien") {
            ScrollView(.vertical) {
                VStack(spacing: theme.space.section) {
                    LazyVGrid(columns: workColumns, alignment: .leading, spacing: theme.space.column) {
                        LifeWorkCards()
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
