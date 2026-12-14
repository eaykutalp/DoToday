import SwiftUI

struct AppearanceLink: View {
  @Environment(Workspace.self) var w
  @Environment(\.design) private var design
  var body: some View {
    SettingsLink {
      HStack(spacing: 8) {
        Image(systemName: "paintpalette.fill").foregroundStyle(design.accent)
        Text(w.t("Görünüm ve dil", "Appearance and language"))
      }.padding(.vertical, 5).contentShape(Rectangle())
    }.help(w.t("Ayarlar", "Settings") + "  ⌘,")
  }
}

struct AppearanceView: View {
  @Environment(Workspace.self) var w
  @Environment(\.design) private var design
  var body: some View {
    @Bindable var w = w
    VStack(alignment: .leading, spacing: 18) {
      Text(w.t("Görünüm ve dil", "Appearance and language")).font(.title2.bold())
      HStack(spacing: 16) {
        ForEach([0, 1, 2], id: \.self) { mode in
          let active = mode == w.theme
          Button {
            w.theme = mode
          } label: {
            VStack(spacing: 8) {
              ThemePreview(mode: mode, appearance: w.appearance)
                .padding(3)
                .overlay(
                  RoundedRectangle(cornerRadius: 12).strokeBorder(
                    active ? design.accent : Color.clear, lineWidth: 2))
              Text([w.t("Sistem", "System"), w.t("Açık", "Light"), w.t("Koyu", "Dark")][mode])
                .fontWeight(active ? .semibold : .regular)
                .foregroundStyle(active ? design.accent : Color.secondary)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        }
      }
      Divider()
      VStack(alignment: .leading, spacing: 13) {
        HStack {
          Text(w.t("Vurgu rengi", "Accent color")).font(.headline)
          Spacer()
          HexField(value: $w.appearance.accent)
          ColorPicker(
            w.t("Özel renk", "Custom color"), selection: colorBinding($w.appearance.accent),
            supportsOpacity: false
          )
          .labelsHidden().help(w.t("Özel renk seç", "Choose a custom color"))
        }
        HStack {
          ForEach(Appearance.presets.indices, id: \.self) { i in
            let name = Appearance.names[i]
            let rgb = Appearance.presets[i]
            Swatch(
              rgb: rgb, selected: w.appearance.accent == rgb, label: w.t(name.0, name.1), size: 29
            ) {
              w.appearance.accent = rgb
            }
            if i < Appearance.presets.count - 1 { Spacer(minLength: 0) }
          }
        }.padding(.horizontal, 3)
      }
      Divider()
      choice(w.t("Arka plan tonu", "Background tint")) {
        Picker("", selection: $w.appearance.tintLevel) {
          Text(w.t("Nötr", "Neutral")).tag(0)
          Text(w.t("Hafif", "Subtle")).tag(1)
          Text(w.t("Belirgin", "Rich")).tag(2)
        }
      }
      choice(w.t("Kart ve satır aralığı", "Card and row spacing")) {
        Picker("", selection: $w.appearance.compact) {
          Text(w.t("Rahat", "Comfortable")).tag(false)
          Text(w.t("Kompakt", "Compact")).tag(true)
        }
      }
      choice(w.t("Dil", "Language")) {
        Picker("", selection: $w.language) {
          Text("Türkçe").tag("tr")
          Text("English").tag("en")
        }
      }
      Divider()
      HStack {
        Button {
          w.appearance = Appearance()
          w.theme = 0
        } label: {
          Label(w.t("Görünümü sıfırla", "Reset appearance"), systemImage: "arrow.counterclockwise")
        }.buttonStyle(.plain).disabled(w.appearance == Appearance() && w.theme == 0)
        Spacer()
        Label(w.t("Otomatik kaydedilir", "Saved automatically"), systemImage: "checkmark.circle")
          .font(.caption).foregroundStyle(.secondary)
      }
    }.padding(24).frame(width: 490).background(design.canvas)
  }

  func choice<Content: View>(_ label: String, @ViewBuilder control: () -> Content) -> some View {
    HStack {
      Text(label)
      Spacer()
      control().pickerStyle(.segmented).tint(design.control).labelsHidden().accessibilityLabel(
        label
      ).frame(width: 252, alignment: .trailing)
    }
  }
}

private struct ThemePreview: View {
  let mode: Int
  let appearance: Appearance
  var body: some View {
    ZStack {
      if mode != 2 { miniature(dark: false) }
      if mode != 1 {
        miniature(dark: true).mask {
          HStack(spacing: 0) {
            if mode == 0 { Color.clear }
            Color.black
          }
        }
      }
    }.frame(height: 78).clipShape(RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.14)))
      .accessibilityHidden(true)
  }
  func miniature(dark: Bool) -> some View {
    let theme = Theme(appearance, dark: dark)
    let ink = dark ? Color.white : Color.black
    return HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 2) {
          ForEach(0..<3) { _ in Circle().fill(ink.opacity(0.28)).frame(width: 4, height: 4) }
        }.padding(.bottom, 4)
        RoundedRectangle(cornerRadius: 2).fill(theme.accent.opacity(0.3)).frame(height: 9)
        ForEach(0..<2) { _ in Capsule().fill(ink.opacity(0.2)).frame(width: 19, height: 3) }
        Spacer(minLength: 0)
      }.padding(6).frame(width: 39).background(theme.sidebar)
      VStack(spacing: appearance.compact ? 3 : 6) {
        HStack {
          Capsule().fill(ink.opacity(0.6)).frame(width: 26, height: 5)
          Spacer()
          RoundedRectangle(cornerRadius: 3).fill(theme.fill).frame(width: 19, height: 9)
        }.padding(.bottom, 2)
        ForEach(0..<(appearance.compact ? 3 : 2), id: \.self) { index in
          HStack(spacing: 4) {
            Image(systemName: index == 0 ? "checkmark.square.fill" : "square")
              .font(.system(size: 8)).foregroundStyle(theme.accent)
            Capsule().fill(ink.opacity(0.3)).frame(height: 3)
            Spacer(minLength: CGFloat(index + 1) * 4)
          }.padding(.horizontal, 5).frame(maxHeight: .infinity)
            .surface(index == 0 ? theme.selected : theme.card, border: ink.opacity(0.09), radius: 4)
        }
      }.padding(8).background(theme.canvas)
    }
  }
}

private func colorBinding(_ value: Binding<Int>) -> Binding<Color> {
  Binding(
    get: { RGB(value.wrappedValue).color },
    set: { color in
      if let rgb = RGB(color: color) { value.wrappedValue = rgb.packed }
    })
}

private struct HexField: View {
  @Environment(Workspace.self) var w
  @Binding var value: Int
  @State private var text = ""
  @FocusState private var editing: Bool
  var body: some View {
    let invalid = editing && RGB(hex: text) == nil
    HStack(spacing: 4) {
      if invalid { Image(systemName: "exclamationmark.circle").foregroundStyle(.red) }
      TextField("#RRGGBB", text: $text)
        .font(.system(.body, design: .monospaced)).textFieldStyle(.roundedBorder)
        .frame(width: 88).focused($editing)
        .onChange(of: value, initial: true) { _, new in
          if RGB(hex: text)?.packed != new { text = RGB(new).hex }
        }
        .onChange(of: text) { _, new in
          if let rgb = RGB(hex: new), value != rgb.packed { value = rgb.packed }
        }
        .onChange(of: editing) { _, active in if !active { text = RGB(value).hex } }
        .onSubmit { editing = false }
    }.help(w.t("Altı basamaklı HEX kodu girin", "Enter a six-digit HEX code"))
  }
}

private struct Swatch: View {
  let rgb: Int
  let selected: Bool
  let label: String
  let size: CGFloat
  let action: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: action) {
      Circle().fill(RGB(rgb).color).frame(width: size, height: size)
        .overlay(Circle().strokeBorder(.primary.opacity(0.09)))
        .overlay {
          if selected {
            Image(systemName: "checkmark").font(.system(size: size * 0.48, weight: .bold))
              .foregroundStyle(RGB(rgb).ink)
          }
        }.padding(3).overlay(
          Circle().strokeBorder(.primary.opacity(selected ? 0.6 : hover ? 0.25 : 0), lineWidth: 1.5)
        )
    }.buttonStyle(.plain).accessibilityLabel(label).help(label)
      .accessibilityAddTraits(selected ? .isSelected : []).onHover { hover = $0 }
  }
}

struct ItemColorPicker: View {
  @Environment(Workspace.self) var w
  @Binding var value: Int
  var body: some View {
    let custom = value >= Theme.customBase
    let raw = Binding<Int>(
      get: {
        if value >= Theme.customBase { return value - Theme.customBase }
        return Theme.palette.indices.contains(value) ? Theme.palette[value] : w.appearance.accent
      }, set: { value = Theme.customBase + $0 })
    VStack(spacing: 10) {
      HStack(spacing: 0) {
        ForEach(Theme.palette.indices, id: \.self) { i in
          Swatch(
            rgb: Theme.palette[i], selected: value == i, label: RGB(Theme.palette[i]).hex, size: 22
          ) { value = i }
          Spacer(minLength: 0)
        }
        ColorPicker(
          w.t("Özel renk", "Custom color"), selection: colorBinding(raw), supportsOpacity: false
        )
        .labelsHidden().help(w.t("Özel renk", "Custom color"))
      }
      HStack {
        Button {
          value = Theme.follow
        } label: {
          Label(
            w.t("Tema rengini kullan", "Use theme color"),
            systemImage: value == Theme.follow ? "checkmark.circle.fill" : "circle")
        }.buttonStyle(.plain)
        Spacer()
        if custom { Text(RGB(raw.wrappedValue).hex).monospaced().foregroundStyle(.secondary) }
      }
    }
  }
}
