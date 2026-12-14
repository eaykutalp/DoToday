import SwiftUI
import Testing
import VaultKit

@testable import DoToday

@Test func accentContrast() throws {
  for value in Appearance.presets + [0x000000, 0xFFFFFF, 0xF8F4B0, 0x000001, 0x777777] {
    let source = RGB(value)
    #expect(RGB(hex: source.hex)?.packed == value)
    #expect(source.readable(dark: true).luminance >= 0.37)
    #expect(source.readable(dark: false).luminance <= 0.12)
    #expect(RGB(color: source.color)?.packed == value)
    let contrast =
      source.ink == Color.white
      ? 1.05 / (source.luminance + 0.05) : (source.luminance + 0.05) / 0.05
    #expect(contrast >= 4.5)
  }
  #expect(RGB(hex: " ABCdeF ")?.packed == 0xABCDEF)
  #expect(RGB(hex: "##ABCDEF") == nil)
  #expect(RGB(hex: "xyz123") == nil)
  #expect(RGB(hex: "#00000") == nil)
}

@MainActor @Test func savedAppearance() throws {
  let suite = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let w = Workspace(defaults: defaults)
  w.appearance = Appearance(accent: 0xE3C5FF, tintLevel: 2, compact: true)
  w.theme = 2
  let restored = Workspace(defaults: defaults)
  #expect(restored.appearance == w.appearance)
  #expect(restored.preferredScheme == .dark)
  let theme = Theme(w.appearance, dark: true)
  #expect(theme.color(Theme.follow) == theme.accent)
  #expect(theme.color(Theme.customBase + 0x123456) == RGB(0x123456).readable(dark: true).color)
  Appearance(accent: -1, tintLevel: 99).save(defaults)
  #expect(Appearance.load(defaults) == Appearance())
}

@MainActor @Test(arguments: [false, true]) func settingsLayout(dark: Bool) throws {
  _ = NSApplication.shared
  let suite = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let w = Workspace(defaults: defaults)
  if dark {
    w.appearance.accent = 0x048889
    w.theme = 2
    w.language = "en"
  }
  let view = NSHostingView(
    rootView: AppearanceView().environment(w)
      .modifier(ThemeModifier(preferences: w.appearance)).environment(
        \.colorScheme, dark ? .dark : .light))
  view.frame = NSRect(origin: .zero, size: view.fittingSize)
  view.layoutSubtreeIfNeeded()
  #expect(view.bounds.width == 490 && view.bounds.height < 610)
  let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
  view.cacheDisplay(in: view.bounds, to: bitmap)
  if let directory = ProcessInfo.processInfo.environment["DOTODAY_THEMES"] {
    let url = URL(fileURLWithPath: directory).appendingPathComponent(
      dark ? "Dark.png" : "Light.png")
    try bitmap.representation(using: .png, properties: [:])?.write(to: url)
  }
}
