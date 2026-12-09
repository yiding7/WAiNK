import SwiftUI

enum ScannerTheme {
    static let plum = Color(red: 0.25, green: 0.13, blue: 0.31)
    static let violet = Color(red: 0.42, green: 0.23, blue: 0.47)
    static let mauve = Color(red: 0.62, green: 0.34, blue: 0.55)
    static let rose = Color(red: 1.00, green: 0.67, blue: 0.85)
    static let mist = Color(red: 0.94, green: 0.85, blue: 0.95)
    static let midnight = Color(red: 0.09, green: 0.055, blue: 0.14)
    static let skyline = LinearGradient(colors: [plum, violet, mauve], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let signal = LinearGradient(colors: [Color(red: 0.74, green: 0.66, blue: 1), rose], startPoint: .leading, endPoint: .trailing)
}
