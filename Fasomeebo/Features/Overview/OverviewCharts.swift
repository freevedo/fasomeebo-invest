import Charts
import SwiftUI

// Swift Charts plots `Int` minor units, so no `Double` is involved in an amount.

/// What the pointer shows.
struct ChartDetail: View {
    struct Line: Identifiable {
        let id = UUID()
        var color: Color?
        var label: String
        var amount: String
    }

    let title: String
    let lines: [Line]
    let totalLabel: String
    let total: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold)
            ForEach(lines) { line in
                row(line.label, line.amount, color: line.color)
            }
            Divider()
            row(totalLabel, total).fontWeight(.semibold)
        }
        .font(.callout)
        .monospacedDigit()
        .fixedSize()
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor))
                .strokeBorder(.separator)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func row(_ label: String, _ amount: String, color: Color? = nil) -> some View {
        HStack(spacing: 6) {
            if let color { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9) }
            Text(label)
            Spacer(minLength: 16)
            Text(amount)
        }
    }
}

private func amountAxis(_ style: AmountStyle, max: Int) -> some AxisContent {
    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
        AxisGridLine()
        AxisValueLabel { if let minor = value.as(Int.self) { Text(style.axis(minor, max: max)) } }
    }
}

private func monthAxis(_ monthCount: Int) -> some AxisContent {
    AxisMarks(values: .stride(by: .month, count: (monthCount + 4) / 5)) { value in
        AxisValueLabel(anchor: .topLeading, collisionResolution: .greedy) {
            if let date = value.as(Date.self) {
                let isYearShown = value.index == 0 || Calendar(identifier: .gregorian).component(.month, from: date) == 1
                Text(date.formatted(isYearShown ? .dateTime.month(.abbreviated).year() : .dateTime.month(.abbreviated)))
            }
        }
    }
}

private extension View {
    /// Reports where the pointer is in the plot.
    func onPlotHover(_ action: @escaping (ChartProxy, CGPoint?) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(.rect).onContinuousHover { phase in
                    guard case .active(let point) = phase, let anchor = proxy.plotFrame else { return action(proxy, nil) }
                    let plot = geometry[anchor]
                    action(proxy, plot.contains(point) ? CGPoint(x: point.x - plot.minX, y: point.y - plot.minY) : nil)
                }
            }
        }
    }
}

// MARK: How much, how fast

struct CumulativeChart: View {
    let overview: Overview
    let style: AmountStyle
    @State private var hovered: Day?

    private var start: Date { overview.days.lowerBound.date }
    /// At least a day later, so that the scale has a length.
    private var end: Date { max(overview.days.upperBound.date, start.addingTimeInterval(86_400)) }
    private var detail: Overview.Point? { overview.cumulative.last { $0.day <= hovered ?? $0.day } }

    var body: some View {
        let maximum = Int(style.minor(overview.investedXOF))
        Chart {
            line(start, 0).accessibilityHidden(true)
            ForEach(overview.cumulative, id: \.day.rawValue) { point in
                line(point.day.date, point.totalXOF)
                    .accessibilityLabel(longDate(point.day.rawValue))
                    .accessibilityValue(
                        "Ce jour\u{00A0}: \(style.spoken(point.addedXOF)). Total investi\u{00A0}: \(style.spoken(point.totalXOF))")
            }
            line(end, overview.investedXOF).accessibilityHidden(true)
            PointMark(x: .value("Date", end), y: .value("Total", maximum))
                .symbolSize(0)
                .annotation(position: .topLeading, spacing: 2) {
                    Text(style.text(overview.investedXOF)).font(.callout).monospacedDigit()
                }
                .accessibilityHidden(true)
            if hovered != nil, let detail {
                RuleMark(x: .value("Date", detail.day.date))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        // From the start of the month, so that the first month has its label.
        .chartXScale(domain: Calendar(identifier: .gregorian).startOfDay(for: overview.days.lowerBound.startOfMonth().date)...end)
        // Room for the last amount above the line.
        .chartYScale(domain: 0...(maximum + maximum / 6 + 1))
        .chartYAxis { amountAxis(style, max: maximum) }
        .chartXAxis { monthAxis(overview.months.count) }
        .onPlotHover { proxy, point in
            hovered = point.flatMap { proxy.value(atX: $0.x, as: Date.self) }.map { Day($0) }
        }
        .overlay(alignment: isDetailTrailing ? .topTrailing : .topLeading) {
            if hovered != nil, let detail {
                ChartDetail(
                    title: longDate(detail.day.rawValue),
                    lines: [.init(label: String(localized: "Ce jour"), amount: style.text(detail.addedXOF))],
                    totalLabel: String(localized: "Total investi"), total: style.text(detail.totalXOF))
            }
        }
    }

    private var isDetailTrailing: Bool {
        guard let detail else { return false }
        return detail.day.date.timeIntervalSince(start) < end.timeIntervalSince(start) / 2
    }

    private func line(_ date: Date, _ total: Int64) -> some ChartContent {
        LineMark(x: .value("Date", date), y: .value("Total investi", Int(style.minor(total))))
            .interpolationMethod(.stepEnd)
            .foregroundStyle(Color.primary)
    }
}

// MARK: When

struct MonthlyChart: View {
    struct Series: Identifiable {
        var id: Int
        var name: String
        var color: Color
    }

    /// Every month to show, without a gap.
    let months: [Overview.Month]
    let style: AmountStyle
    /// In the order of their colours.
    let series: [Series]
    let seriesID: (UUID?) -> Int
    var showsLegend = true
    @State private var hovered: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            chart
            if showsLegend { legend }
        }
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(series) { series in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(series.color).frame(width: 10, height: 10)
                    Text(series.name).font(.callout).lineLimit(1)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var chart: some View {
        let maximum = Int(style.minor(months.map(\.totalXOF).max() ?? 0))
        return Chart {
            ForEach(months.filter { $0.totalXOF > 0 }, id: \.id) { month in
                ForEach(parts(month), id: \.series.id) { part in
                    BarMark(
                        x: .value("Mois", date(month.id), unit: .month, calendar: Calendar(identifier: .gregorian)),
                        y: .value("Montant", Int(style.minor(part.amountXOF))), width: .ratio(0.7))
                        .foregroundStyle(part.series.color)
                        .opacity(hovered == nil || hovered == month.id ? 1 : 0.35)
                        .accessibilityLabel("\(monthName(month.id)), \(part.series.name)")
                        .accessibilityValue(
                            "\(style.spoken(part.amountXOF)). Total du mois\u{00A0}: \(style.spoken(month.totalXOF))")
                }
            }
        }
        .chartXScale(domain: date(months.first?.id ?? 197001)...date(nextMonth(months.last?.id ?? 197001)))
        .chartYAxis { amountAxis(style, max: maximum) }
        .chartXAxis { monthAxis(months.count) }
        .onPlotHover { proxy, point in
            let month = point.flatMap { proxy.value(atX: $0.x, as: Date.self) }.map { Day($0).month }
            hovered = months.contains { $0.id == month && $0.totalXOF > 0 } ? month : nil
        }
        .overlay(alignment: isDetailTrailing ? .topTrailing : .topLeading) {
            if let month = months.first(where: { $0.id == hovered }) {
                ChartDetail(
                    title: monthName(month.id),
                    lines: parts(month).map {
                        .init(color: $0.series.color, label: $0.series.name, amount: style.text($0.amountXOF))
                    },
                    totalLabel: String(localized: "Total"), total: style.text(month.totalXOF))
            }
        }
    }

    private var isDetailTrailing: Bool {
        (months.firstIndex { $0.id == hovered } ?? 0) < months.count / 2
    }

    private func parts(_ month: Overview.Month) -> [(series: Series, amountXOF: Int64)] {
        series.compactMap { series in
            let amount = month.projects.filter { seriesID($0.key) == series.id }.reduce(0) { $0 + $1.amountXOF }
            return amount == 0 ? nil : (series, amount)
        }
    }

    private func date(_ month: Int) -> Date {
        Calendar(identifier: .gregorian).startOfDay(for: Day(rawValue: month * 100 + 1)!.date)
    }

    private func nextMonth(_ month: Int) -> Int { month % 100 == 12 ? month + 89 : month + 1 }
}

// MARK: Where, and who

/// Horizontal bars with their amount written next to them.
struct BarList: View {
    struct Row: Identifiable {
        var id: String
        var label: String
        var amountXOF: Int64
        var amountText: String
        var spoken: String
        var color: Color
        var detail: ChartDetail?
    }

    let rows: [Row]
    let style: AmountStyle
    /// Shared by the lists that are compared, in francs.
    let largestXOF: Int64
    var labelWidth: CGFloat = 150
    @State private var hovered: String?

    private static let rowHeight: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    Text(row.label)
                        .font(.callout)
                        .lineLimit(1)
                        .frame(width: labelWidth, height: Self.rowHeight, alignment: .leading)
                        .opacity(opacity(row))
                        .help(row.label)
                }
            }
            .accessibilityHidden(true)
            chart
        }
        .overlay(alignment: isDetailAbove ? .bottomTrailing : .topTrailing) {
            if let index = hoveredIndex, let detail = rows[index].detail {
                detail.offset(y: (isDetailAbove ? CGFloat(index - rows.count) : CGFloat(index + 1)) * Self.rowHeight)
            }
        }
        .zIndex(hovered == nil ? 0 : 1)
    }

    private var chart: some View {
        let smallest = min(rows.map(\.amountXOF).min() ?? 0, 0)
        return Chart(rows) { row in
            BarMark(
                x: .value("Montant", Int(style.minor(row.amountXOF))), y: .value("Nom", row.id), height: .fixed(16))
                .foregroundStyle(row.color)
                .opacity(opacity(row))
                .annotation(position: .trailing, spacing: 6) {
                    Text(row.amountText).font(.callout).monospacedDigit().fixedSize().opacity(opacity(row))
                }
                .accessibilityLabel(row.label)
                .accessibilityValue(row.spoken)
            if smallest < 0 { RuleMark(x: .value("Zéro", 0)).foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1)).accessibilityHidden(true) }
        }
        // The amounts are written to the right of the bars.
        .chartXScale(
            domain: Int(style.minor(smallest))...Int(max(style.minor(largestXOF) * 8 / 5, -style.minor(smallest) * 3 / 2, 1)))
        .chartYScale(domain: rows.map(\.id))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .onPlotHover { proxy, point in hovered = point.flatMap { proxy.value(atY: $0.y, as: String.self) } }
        .frame(height: CGFloat(rows.count) * Self.rowHeight)
    }

    private var hoveredIndex: Int? { rows.firstIndex { $0.id == hovered } }
    private var isDetailAbove: Bool { (hoveredIndex ?? 0) > 2 }
    private func opacity(_ row: Row) -> Double { hovered == nil || hovered == row.id ? 1 : 0.35 }
}
