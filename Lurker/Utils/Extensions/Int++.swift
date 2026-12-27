//
//  Int++.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 19/06/2025.
//

import Foundation

nonisolated extension Int {
    /// Format large numbers with k (thousands) or M (millions) suffix
    /// Examples: 1500 -> "1.5k", 1500000 -> "1.5M"
    var formatted: String {
        let number = Double(abs(self))
        let sign = self < 0 ? "-" : ""
        
        // Round to one decimal before choosing the format, so 999,999 reads "1M"
        // rather than "1000.0k" and 1,001 reads "1k" rather than "1.0k".
        func compact(_ value: Double, _ suffix: String) -> String {
            let rounded = (value * 10).rounded() / 10
            let format = rounded.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.1f"
            let digits = unsafe String(format: format, rounded)
            return sign + digits + suffix
        }

        switch number {
        case 999_950...:
            return compact(number / 1_000_000.0, "M")
        case 1_000...:
            return compact(number / 1_000.0, "k")
        default:
            return String(self)
        }
    }
}

nonisolated extension Optional where Wrapped == Int {
    var formatted: String {
        switch self {
        case .some(let value):
            return value.formatted
        case .none:
            return "0"
        }
    }
}
