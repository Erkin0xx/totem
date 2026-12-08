import Charts
import SwiftUI

/// Courbe de la veille par demi-heure, en barres, et même jour de la semaine précédente en
/// ligne pointillée. Abscisse en heures écoulées depuis minuit pour aligner les jours de 23 et 25 h.
struct EnergyDayChart: View {
    @Environment(\.theme) private var theme
    let summary: EnergySummary
    let time: TimeContext

    private struct Bar: Identifiable {
        var id: Date
        var startHour: Double
        var kW: Double
    }

    private struct LinePoint: Identifiable {
        var id: Date
        var hour: Double
        var kW: Double
        /// Les trous coupent la ligne au lieu d'être enjambés.
        var segment: Int
    }

    var body: some View {
        let bars = Self.bars(summary.day)
        let line = summary.reference.map(Self.line) ?? []
        let span = max(hours(of: summary.day), summary.reference.map(hours) ?? 0)
        Chart {
            barMarks(bars, peak: summary.day.peakSlot)
            lineMarks(line)
        }
        .chartXScale(domain: 0...span)
        .chartXAxis {
            AxisMarks(values: Array(stride(from: 0.0, through: span, by: 3))) { value in
                AxisGridLine().foregroundStyle(theme.colors.separator)
                AxisValueLabel {
                    if let hour = value.as(Double.self) {
                        Text(axisLabel(hour, span: span))
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(theme.colors.separator)
                AxisValueLabel {
                    if let kW = value.as(Double.self) {
                        Text("\(FrenchFormat(time: time).decimal(kW, fractionDigits: kW < 10 && kW != kW.rounded() ? 1 : 0)) kW")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Courbe de consommation par demi-heure")
        .accessibilityValue(spokenValue)
    }

    @ChartContentBuilder
    private func barMarks(_ bars: [Bar], peak: Date?) -> some ChartContent {
        ForEach(bars) { bar in
            let start: Double = bar.startHour + 0.04
            let end: Double = bar.startHour + 0.46
            // Barres sur un axe continu : `RectangleMark` accepte les quatre bornes, `BarMark` non.
            RectangleMark(
                xStart: .value("Début", start),
                xEnd: .value("Fin", end),
                yStart: .value("Base", 0.0),
                yEnd: .value("Puissance", bar.kW)
            )
            .foregroundStyle(bar.id == peak ? theme.colors.warning : EnergyDayChart.barFill(theme))
        }
    }

    @ChartContentBuilder
    private func lineMarks(_ line: [LinePoint]) -> some ChartContent {
        ForEach(line) { point in
            LineMark(
                x: .value("Heure", point.hour),
                y: .value("Puissance", point.kW),
                series: .value("Tronçon", point.segment)
            )
            .interpolationMethod(.stepCenter)
            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .foregroundStyle(theme.colors.textMuted)
        }
    }

    /// Barres en blanc à 22 % (spécification, section 4.3) : seul le pic est en couleur.
    static func barFill(_ theme: Theme) -> Color {
        theme.colors.text.opacity(0.22)
    }

    private func hours(of day: EnergyDay) -> Double {
        Double(day.expectedSlots) / 2
    }

    /// « 0 h », « 3 h »… lus sur l'horloge du jour, donc justes un jour de changement d'heure.
    private func axisLabel(_ hour: Double, span: Double) -> String {
        if hour >= span - 0.01 { return "24 h" }
        let wall = time.wallClock(of: summary.day.date.addingTimeInterval(hour * 3600))
        return "\(wall.hour) h"
    }

    private var spokenValue: String {
        let format = EnergyFormat(time: time)
        var parts = ["Total \(format.kWh(summary.day.totalKWh))"]
        if let peak = summary.day.maxPowerW, let at = summary.day.maxPowerAt {
            parts.append("pic de \(format.power(peak)) de \(format.slot(at))")
        }
        if !summary.day.isComplete { parts.append(format.missing(summary.day.missingSlots)) }
        return parts.joined(separator: ", ")
    }

    private static func bars(_ day: EnergyDay) -> [Bar] {
        day.points.map { point in
            Bar(id: point.start, startHour: point.start.timeIntervalSince(day.date) / 3600, kW: point.watts / 1000)
        }
    }

    private static func line(_ day: EnergyDay) -> [LinePoint] {
        var segment = 0
        var previous: Date?
        return day.points.map { point in
            if let previous, point.start.timeIntervalSince(previous) > EnergyDayBuilder.slotSeconds { segment += 1 }
            previous = point.start
            return LinePoint(id: point.start, hour: point.start.timeIntervalSince(day.date) / 3600 + 0.25,
                             kW: point.watts / 1000, segment: segment)
        }
    }
}

/// Trait pointillé de la légende, comme la ligne de la semaine précédente.
struct DashedLegendLine: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: 22, y: 1))
        }
        .stroke(theme.colors.textMuted, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
        .frame(width: 22, height: 2)
    }
}

/// Sans courbe de charge : deux barres de total, la veille et la semaine précédente.
struct EnergyTotalsChart: View {
    @Environment(\.theme) private var theme
    let summary: EnergySummary
    let labels: (day: String, reference: String)
    let time: TimeContext

    var body: some View {
        Chart {
            BarMark(x: .value("Jour", labels.day), y: .value("kWh", summary.day.totalKWh), width: .fixed(90))
                .foregroundStyle(theme.colors.primary)
            if let reference = summary.reference {
                BarMark(x: .value("Jour", labels.reference), y: .value("kWh", reference.totalKWh), width: .fixed(90))
                    .foregroundStyle(EnergyDayChart.barFill(theme))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(theme.colors.separator)
                AxisValueLabel().foregroundStyle(theme.colors.textMuted)
            }
        }
        .chartXAxis {
            AxisMarks { _ in
                AxisValueLabel().font(TotemFont.body).foregroundStyle(theme.colors.textMuted)
            }
        }
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Total de la journée comparé à la semaine précédente")
        .accessibilityValue(spokenValue)
    }

    private var spokenValue: String {
        let format = EnergyFormat(time: time)
        var parts = ["\(labels.day) : \(format.kWh(summary.day.totalKWh))"]
        if let reference = summary.reference {
            parts.append("\(labels.reference) : \(format.kWh(reference.totalKWh))")
        }
        if let sentence = format.comparisonSentence(summary) { parts.append(sentence) }
        return parts.joined(separator: ", ")
    }
}
