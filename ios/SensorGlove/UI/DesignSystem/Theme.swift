import SwiftUI
import UIKit

/// Colour tokens (ARCHITECTURE §5). Each adapts to light and dark mode.
enum Palette {
  static let brand: Color = dynamic(light: 0x4F46E5, dark: 0x818CF8)
  static let success: Color = dynamic(light: 0x16A34A, dark: 0x4ADE80)
  static let warning: Color = dynamic(light: 0xD97706, dark: 0xFBBF24)
  static let danger: Color = dynamic(light: 0xDC2626, dark: 0xF87171)
  static let emergency: Color = dynamic(light: 0xB91C1C, dark: 0xB91C1C)
  // Fixed in both modes: white text on these fills is at least 4.8:1.
  static let brandFill: Color = dynamic(light: 0x4F46E5, dark: 0x4F46E5)
  static let heroEnd: Color = dynamic(light: 0x7C3AED, dark: 0x7C3AED)
  static let alertStart: Color = dynamic(light: 0xDC2626, dark: 0xDC2626)
  static let background = Color(uiColor: .systemGroupedBackground)
  static let card = Color(uiColor: .secondarySystemGroupedBackground)
  static let track = Color(uiColor: .tertiarySystemFill)

  private static func dynamic(light: UInt32, dark: UInt32) -> Color {
    Color(uiColor: UIColor { traits in
      Palette.rgb(traits.userInterfaceStyle == .dark ? dark : light)
    })
  }

  private static func rgb(_ hex: UInt32) -> UIColor {
    let red = CGFloat((hex >> 16) & 0xFF) / 255.0
    let green = CGFloat((hex >> 8) & 0xFF) / 255.0
    let blue = CGFloat(hex & 0xFF) / 255.0
    return UIColor(red: red, green: green, blue: blue, alpha: 1)
  }
}

enum Typo {
  static let display = Font.system(size: 34, weight: .bold, design: .rounded)
  static let title = Font.system(.title2, design: .rounded).weight(.semibold)
  static let headline = Font.headline
  static let body = Font.body
  static let caption = Font.caption
  static let metric = Font.system(.callout, design: .rounded).monospacedDigit()
}

enum Space {
  static let xs: CGFloat = 4
  static let s: CGFloat = 8
  static let m: CGFloat = 12
  static let l: CGFloat = 16
  static let xl: CGFloat = 24
  static let xxl: CGFloat = 32
  static let cardRadius: CGFloat = 20
  static let buttonRadius: CGFloat = 14
}
