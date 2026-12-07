import SwiftUI

/// Provisoire (socle) : horloge géante. Le lot Écrans ajoute le déclenchement après N minutes, l'agenda et la météo.
struct StandbyView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(FrenchFormat(time: services.environment.time).clock(context.date))
                .font(.system(size: 200, weight: .bold).monospacedDigit())
                .foregroundStyle(theme.colors.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { services.router.dismiss(.standby) }
    }
}
