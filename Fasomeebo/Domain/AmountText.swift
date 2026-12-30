import Foundation

/// Amounts as typed and shown, in French. No Double is involved.
enum AmountText {
    private static let french = Locale(identifier: "fr_FR")

    /// Minor units, or nil when the text is not clearly an amount: an ambiguous "1.500" in euros
    /// is refused, not guessed. Too many digits read as Int64.max, which Validation rejects.
    static func minor(_ text: String, _ currency: Currency) -> Int64? {
        let compact = text.filter { !$0.isWhitespace }
        let isNegative = compact.hasPrefix("-")
        let unsigned = isNegative ? String(compact.dropFirst()) : compact
        let digits: String
        switch currency {
        case .xof:
            guard unsigned.wholeMatch(of: /[0-9]+|[0-9]{1,3}(\.[0-9]{3})+/) != nil else { return nil }
            digits = unsigned.filter { $0 != "." }
        case .eur:
            guard let match = unsigned.wholeMatch(of: /([0-9]+)(?:[.,]([0-9]{1,2}))?/) else { return nil }
            digits = match.1 + (match.2 ?? "").padding(toLength: 2, withPad: "0", startingAt: 0)
        }
        let value = Int64(digits) ?? .max
        return isNegative ? -value : value
    }

    /// Without the currency, as in a text field: "500,00" or "327 979".
    static func number(_ minor: Int64, _ currency: Currency) -> String {
        switch currency {
        case .xof: minor.formatted(.number.locale(french))
        case .eur: (Decimal(minor) / 100).formatted(.number.precision(.fractionLength(2)).locale(french))
        }
    }

    static func full(_ money: Money) -> String {
        "\(number(money.minor, money.currency))\u{00A0}\(money.currency.symbol)"
    }

    /// The same figure in another currency's notation: "500,00" in euros becomes "500" in francs.
    /// Text that has no such notation is returned as typed.
    static func rewritten(_ text: String, from old: Currency, to new: Currency) -> String {
        guard old != new, let value = minor(text, old), abs(value) <= Validation.maxMinor else { return text }
        if new == .eur { return number(value * 100, .eur) }
        return value % 100 == 0 ? number(value / 100, .xof) : text
    }
}

extension Currency {
    var symbol: String { self == .eur ? "€" : "FCFA" }
}
