import AppKit
import SwiftUI

/// Francs shown in the chosen currency. Each amount is converted once, never added up in euros.
struct AmountStyle {
    var currency: Currency

    func minor(_ xof: Int64) -> Int64 { currency == .xof ? xof : Conversion.euroCents(fromXOF: xof) }

    func text(_ xof: Int64) -> String { AmountText.full(Money(minor: minor(xof), currency: currency)) }

    /// For VoiceOver, which would spell out "FCFA".
    func spoken(_ xof: Int64) -> String {
        AmountText.number(minor(xof), currency) + "\u{00A0}" + (currency == .xof ? "francs CFA" : "euros")
    }

    /// Short text for an axis: "1,5 M FCFA" when the axis reaches a million, else "800 000 FCFA".
    func axis(_ minor: Int, max: Int) -> String {
        let unit = currency == .xof ? 1 : 100
        let french = Locale(identifier: "fr_FR")
        let value = Decimal(minor) / Decimal(unit)
        let isMillions = max >= 1_000_000 * unit && minor != 0
        let number = (isMillions ? value / 1_000_000 : value)
            .formatted(.number.precision(.fractionLength(0...2)).locale(french))
        return number + "\u{00A0}" + (isMillions ? "M\u{00A0}" : "") + currency.symbol
    }
}

/// The first five investment projects ever created have a colour, which nothing changes. The others share a grey.
struct ProjectColors {
    static let palette: [Color] = [
        Color(light: 0x1F4C8C, dark: 0x6A9BFB), Color(light: 0xA04401, dark: 0xEF7C2B),
        Color(light: 0x027166, dark: 0x82F7CC), Color(light: 0x6E0043, dark: 0xE49CB8),
        Color(light: 0xA05EE5, dark: 0x7A5BE2),
    ]
    static let grey = Color(light: 0x8C8C92, dark: 0x7A7A82)
    /// For what is not a project.
    static let neutral = Color(light: 0x54606E, dark: 0xA9B4C2)

    let slots: [UUID: Int]

    init(_ projects: [Project]) {
        let first = projects.filter(\.isInvestment)
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            .prefix(Self.palette.count)
        slots = Dictionary(uniqueKeysWithValues: first.enumerated().map { ($1.id, $0) })
    }

    func color(_ project: UUID?) -> Color {
        project.flatMap { slots[$0] }.map { Self.palette[$0] } ?? Self.grey
    }
}

private extension Color {
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension EntryFilter.Period {
    var label: String {
        switch self {
        case .all: String(localized: "Toutes les périodes")
        case .thisMonth: String(localized: "Ce mois-ci")
        case .thisYear: String(localized: "Cette année")
        case .last12Months: String(localized: "12 derniers mois")
        case .custom(let days): "\(shortDate(days.lowerBound)) – \(shortDate(days.upperBound))"
        }
    }
}

func shortDate(_ day: Day) -> String { day.date.formatted(.dateTime.day().month(.abbreviated).year()) }

/// "décembre 2026", from yyyymm.
func monthName(_ month: Int) -> String {
    Day(rawValue: month * 100 + 1)?.date.formatted(.dateTime.month(.wide).year()) ?? ""
}

func entryCount(_ count: Int) -> String {
    count < 2 ? String(localized: "\(count) opération") : String(localized: "\(count) opérations")
}
