import Foundation

enum Currency: String, CaseIterable, Codable {
    case eur = "EUR"
    case xof = "XOF"
}

/// An amount in minor units: euro cents, or whole francs (the XOF has no subunit).
struct Money: Hashable {
    var minor: Int64
    var currency: Currency

    /// Value in whole francs at the fixed parity.
    var inXOF: Int64 {
        currency == .xof ? minor : Conversion.xof(fromEuroCents: minor)
    }
}

enum Conversion {
    /// Fixed parity: 1 EUR = 655.957 XOF. Built from integers so no Double is involved.
    static let xofPerEuro = Decimal(655_957) / 1000

    /// Rounded half up to whole francs. Clamped to Int64, so typing an absurd amount cannot
    /// crash the app; Validation rejects it.
    static func xof(fromEuroCents cents: Int64) -> Int64 {
        var exact = Decimal(cents) * xofPerEuro / 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &exact, 0, .plain)
        let clamped = min(max(rounded, Decimal(Int64.min)), Decimal(Int64.max))
        return NSDecimalNumber(decimal: clamped).int64Value
    }
}
