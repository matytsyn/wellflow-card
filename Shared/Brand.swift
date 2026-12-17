import AppKit
import CoreText
import SwiftUI

enum Brand {
    static let background = Color(red: 10 / 255, green: 10 / 255, blue: 11 / 255)
    static let accent = Color(red: 215 / 255, green: 1, blue: 60 / 255)
    static let muted = Color(red: 145 / 255, green: 145 / 255, blue: 145 / 255)
    static let border = Color.white.opacity(0.10)

    static func loadFonts() {
        for name in ["Inter-Regular", "Inter-SemiBold", "Inter-Bold"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func font(_ size: CGFloat, _ weight: String = "Regular") -> Font {
        .custom("Inter-\(weight)", size: size)
    }
    static func dollars(_ amount: Decimal?, spending: Bool = false) -> String {
        guard let amount else { return "—" }
        let magnitude = abs(amount)
        if spending, magnitude > 0, magnitude < Decimal(string: "0.000001")! {
            return amount < 0 ? "−<$0.000001" : "<$0.000001"
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = spending && magnitude < 1 ? 6 : 2
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "—"
    }
}
