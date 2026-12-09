import SwiftUI

/// Pose d'un statut du jour (RTT, CP, JTT, Limoges) pour aujourd'hui, un autre jour ou une période,
/// et liste des statuts à venir avec retrait de ceux posés par Totem. Ouverte depuis un jour de la bande de la
/// semaine (`focus`), elle montre d'abord ce jour : son statut, ses rendez-vous, et le propose pour la pose.
struct DayStatusSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var focus: AgendaDay?

    enum When: String, CaseIterable, Identifiable {
        case today, tomorrow, day, period
        var id: String { rawValue }
        var label: String {
            switch self {
            case .today: "Aujourd'hui"
            case .tomorrow: "Demain"
            case .day: "Un autre jour"
            case .period: "Une période"
            }
        }
    }

    @State private var kind = DayStatusKind.rtt
    @State private var when = When.today
    @State private var day = Date()
    @State private var lastDay = Date()
    @State private var upcoming: [DayStatus] = []
    @State private var message: String?
    @State private var isWorking = false

    var body: some View {
        let time = services.environment.time
        let format = FrenchFormat(time: time)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.space.section) {
                    if let focus {
                        DayFocusSummary(day: focus, format: format)
                    }
                    CardLabel("Statut")
                    HStack(spacing: 12) {
                        ForEach(DayStatusKind.allCases) { option in
                            choice(option.title, isSelected: kind == option) { kind = option }
                        }
                    }
                    CardLabel("Quand")
                    HStack(spacing: 12) {
                        ForEach(When.allCases) { option in
                            choice(option.label, isSelected: when == option) { when = option }
                        }
                    }
                    if when == .day || when == .period {
                        VStack(spacing: 8) {
                            DatePicker(when == .period ? "Du" : "Jour", selection: $day, displayedComponents: .date)
                            if when == .period {
                                DatePicker("Au", selection: $lastDay, in: day..., displayedComponents: .date)
                            }
                        }
                        .font(TotemFont.bodyBold)
                        .frame(minHeight: theme.space.minTouch)
                        .environment(\.timeZone, time.timeZone)
                        .environment(\.calendar, time.calendar)
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                    }
                    Button {
                        Task { await place() }
                    } label: {
                        Text("Poser \(kind.title) : \(DayStatusRules.daysText(selectedDays(time: time), format: format))")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                    .disabled(isWorking)
                    if let message {
                        Text(message)
                            .font(TotemFont.status)
                            .foregroundStyle(theme.colors.textMuted)
                    }

                    SectionTitle("À venir")
                    if upcoming.isEmpty {
                        Text("Aucun statut posé.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                    LazyVStack(spacing: 10) {
                        ForEach(upcoming) { status in
                            row(status, format: format)
                        }
                    }
                }
                .padding(24)
            }
            .background(theme.colors.background)
            .navigationTitle(focus.map { format.longDate($0.date) } ?? "Statut du jour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                        .font(TotemFont.bodyBold)
                }
            }
        }
        .tint(theme.colors.accent)
        .preferredColorScheme(theme.colorScheme)
        .task {
            let now = services.environment.clock.now
            day = focus?.date ?? now
            lastDay = day
            if let focus, !focus.isToday {
                let time = services.environment.time
                when = time.isSameDay(focus.date, time.startOfDay(now, offsetDays: 1)) ? .tomorrow : .day
            }
            await reload()
        }
    }

    private func choice(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(TotemFont.bodyBold)
                .foregroundStyle(isSelected ? theme.colors.primaryText : theme.colors.text)
                .frame(maxWidth: .infinity, minHeight: theme.space.minTouch)
                .background(isSelected ? theme.colors.primary : theme.colors.surface,
                            in: .rect(cornerRadius: theme.shape.controlRadius))
                .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func row(_ status: DayStatus, format: FrenchFormat) -> some View {
        HStack(spacing: 12) {
            Text(status.kind.title)
                .font(TotemFont.bodyBold)
                .foregroundStyle(theme.colors.primaryText)
                .padding(.horizontal, 12)
                .frame(minWidth: 84, minHeight: 32)
                .background(theme.colors.positive, in: Capsule())
            Text(DayStatusRules.daysText(status.interval, format: format))
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.text)
            Spacer()
            if status.isOwnedByTotem {
                Button("Retirer") {
                    Task { await remove(status) }
                }
                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                .disabled(isWorking)
                .accessibilityLabel("Retirer \(status.kind.title), \(DayStatusRules.daysText(status.interval, format: format))")
            } else {
                Text("Posé hors de Totem")
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 72)
        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
    }

    private func selectedDays(time: TimeContext) -> DateInterval {
        let now = services.environment.clock.now
        return switch when {
        case .today: time.dayInterval(containing: now)
        case .tomorrow: time.dayInterval(containing: time.startOfDay(now, offsetDays: 1))
        case .day: time.dayInterval(containing: day)
        case .period: DayStatusRules.days(from: day, through: max(day, lastDay), time: time)
        }
    }

    private func place() async {
        isWorking = true
        defer { isWorking = false }
        let time = services.environment.time
        let days = selectedDays(time: time)
        do {
            try await services.calendar.setStatus(kind, days: days)
            message = "\(kind.title) posé : \(DayStatusRules.daysText(days, format: FrenchFormat(time: time)))."
        } catch {
            message = error.localizedDescription
        }
        await reload()
    }

    private func remove(_ status: DayStatus) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await services.calendar.removeStatus(status)
            message = "\(status.kind.title) retiré."
        } catch {
            message = error.localizedDescription
        }
        await reload()
    }

    private func reload() async {
        let time = services.environment.time
        let start = time.startOfDay(services.environment.clock.now)
        let end = time.startOfDay(start, offsetDays: 365)
        upcoming = await services.calendar.dayStatuses(in: DateInterval(start: start, end: end))
    }
}

/// Le jour touché dans la bande de la semaine : statut, rendez-vous, anniversaires et bacs.
private struct DayFocusSummary: View {
    @Environment(\.theme) private var theme
    let day: AgendaDay
    let format: FrenchFormat

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.grid) {
            if let tag = day.tag {
                Text(tag.label)
                    .font(TotemFont.bodyBold)
                    .foregroundStyle(theme.colors.text)
            }
            if day.events.isEmpty && day.birthdays.isEmpty && day.bins.isEmpty {
                Text("Rien de prévu")
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            }
            ForEach(day.birthdays) { birthday in
                line(color: nil, symbol: "gift.fill", title: "Anniversaire de \(birthday.name)",
                     trailing: birthday.age.map { "\($0) ans" } ?? "")
            }
            ForEach(day.events) { event in
                line(color: Color(hexString: event.colorHex), symbol: nil, title: event.title,
                     trailing: event.isAllDay ? "Journée" : "\(format.clock(event.start)) à \(format.clock(event.end))")
            }
            ForEach(day.bins) { bin in
                line(color: Color(hexString: bin.colorHex), symbol: "trash.fill", title: "\(bin.label) ramassé", trailing: "")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.controlRadius))
    }

    private func line(color: Color?, symbol: String?, title: String, trailing: String) -> some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color ?? theme.colors.textMuted)
                    .frame(width: 24)
            } else {
                Capsule()
                    .fill(color ?? theme.colors.textMuted)
                    .frame(width: 4, height: 24)
                    .frame(width: 24)
            }
            Text(title)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.text)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(trailing)
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .fixedSize()
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}
