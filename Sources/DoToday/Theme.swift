import SwiftUI

struct RGB: Equatable, Sendable {
  let red, green, blue: Double

  init(_ value: Int) {
    red = Double(value >> 16 & 255) / 255
    green = Double(value >> 8 & 255) / 255
    blue = Double(value & 255) / 255
  }
  init?(hex: String) {
    var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if digits.hasPrefix("#") { digits.removeFirst() }
    guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = Int(digits, radix: 16)
    else { return nil }
    self.init(value)
  }
  init?(color: Color) {
    guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
    func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    self.init(
      byte(srgb.redComponent) << 16 | byte(srgb.greenComponent) << 8 | byte(srgb.blueComponent))
  }
  var packed: Int {
    Int((red * 255).rounded()) << 16 | Int((green * 255).rounded()) << 8
      | Int((blue * 255).rounded())
  }
  var hex: String { String(format: "#%06X", packed) }
  var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
  var luminance: Double {
    func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }
  var ink: Color { luminance > 0.179 ? .black : .white }
  func mix(_ other: RGB, _ amount: Double) -> RGB {
    func blend(_ a: Double, _ b: Double) -> Int { Int(((a + (b - a) * amount) * 255).rounded()) }
    return RGB(
      blend(red, other.red) << 16 | blend(green, other.green) << 8 | blend(blue, other.blue))
  }
  // Keep the user's exact color for solid fills, adjust text and symbols for the surface.
  func readable(dark: Bool) -> RGB {
    let end = RGB(dark ? 0xffffff : 0)
    for i in 0...20 {
      let candidate = mix(end, Double(i) / 20)
      if dark ? candidate.luminance >= 0.37 : candidate.luminance <= 0.12 { return candidate }
    }
    return end
  }
}

struct Appearance: Codable, Equatable, Sendable {
  var accent = 0x7956B5
  var tintLevel = 1
  var compact = false
  static let presets = [
    0x7956B5, 0x5058CE, 0x2474D5, 0x048889, 0x288153, 0xD89517, 0xD75A35, 0xC33866, 0x585C70,
  ]
  static let names = [
    ("Lavanta", "Lavender"), ("İndigo", "Indigo"), ("Okyanus", "Ocean"), ("Turkuaz", "Teal"),
    ("Orman", "Forest"), ("Bal", "Honey"), ("Mercan", "Coral"), ("Ahududu", "Raspberry"),
    ("Grafit", "Graphite"),
  ]
  static func load(_ defaults: UserDefaults) -> Self {
    guard let data = defaults.data(forKey: "appearance"),
      let result = try? JSONDecoder().decode(Self.self, from: data),
      (0...0xffffff).contains(result.accent), (0...2).contains(result.tintLevel)
    else { return Self() }
    return result
  }
  func save(_ defaults: UserDefaults) {
    defaults.set(try? JSONEncoder().encode(self), forKey: "appearance")
  }
}

struct Theme: Sendable {
  let accent, fill, ink, canvas, sidebar, card, selected, control: Color
  let compact: Bool
  let dark: Bool
  let colors: [Color]
  static let palette = [
    0x835EBD, 0x86868D, 0x2BA854, 0x2681E4, 0xEC8216, 0xDF3B79, 0x199CA5, 0xDD4141, 0x5655CF,
    0xE2AE12,
  ]
  private static let darkPalette = palette.map { RGB($0).readable(dark: true).color }
  private static let lightPalette = palette.map { RGB($0).readable(dark: false).color }
  // Existing vaults store palette indices. Reserve one extra value for the live theme.
  static let follow = 10
  static let customBase = 0x1000000

  init(_ preferences: Appearance, dark: Bool) {
    self.dark = dark
    compact = preferences.compact
    let raw = RGB(preferences.accent)
    let readable = raw.readable(dark: dark)
    accent = readable.color
    control = raw.readable(dark: false).color
    fill = raw.color
    ink = raw.ink
    let base = RGB(dark ? 0x19191C : 0xFBFBFC)
    let amount = Double(preferences.tintLevel)
    canvas = base.mix(readable, amount * (dark ? 0.037 : 0.018)).color
    sidebar = RGB(dark ? 0x202023 : 0xF4F4F6).mix(readable, amount * (dark ? 0.095 : 0.059)).color
    let surface = RGB(dark ? 0x29292D : 0xFFFFFF)
    card = surface.mix(readable, amount * (dark ? 0.024 : 0.005)).color
    selected = surface.mix(readable, dark ? 0.15 : 0.085).color
    colors = dark ? Self.darkPalette : Self.lightPalette
  }
  func color(_ value: Int) -> Color {
    if colors.indices.contains(value) { return colors[value] }
    if (Self.customBase...(Self.customBase + 0xffffff)).contains(value) {
      return RGB(value - Self.customBase).readable(dark: dark).color
    }
    return accent
  }
}

extension EnvironmentValues {
  @Entry var design = Theme(Appearance(), dark: false)
}

struct ThemeModifier: ViewModifier {
  @Environment(\.colorScheme) var scheme
  let preferences: Appearance
  func body(content: Content) -> some View {
    let theme = Theme(preferences, dark: scheme == .dark)
    content.environment(\.design, theme).tint(theme.accent)
  }
}

struct NavigationHover: ViewModifier {
  @State private var hovered = false
  func body(content: Content) -> some View {
    content.background(.primary.opacity(hovered ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 7))
      .onHover { hovered = $0 }
  }
}
