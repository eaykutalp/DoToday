import SwiftUI
import Testing
import VaultKit

@testable import DoToday

@MainActor @Test(arguments: [false, true]) func layout(overview: Bool) throws {
  _ = NSApplication.shared
  let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: base) }
  let folder = base.appendingPathComponent("Çalışma Alanı")
  let suite = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let w = Workspace(defaults: defaults)
  if !overview {
    w.appearance.accent = 0x048889
    w.appearance.tintLevel = 2
  }
  w.vault = try Vault(folder: folder, create: true)
  var g = Grouping("Agency OS")
  g.summary = "Ajansın geliştirme, tasarım ve pazarlama çalışmalarını takip et."
  var h = Grouping("Geliştirme", parent: g.id)
  h.icon = "chevron.left.forwardslash.chevron.right"
  h.summary = "Agency OS’un geliştirme süreçleri, teknik görevler ve teslimatlar."
  w.save(.group(g))
  var design = Grouping("Tasarım", parent: g.id)
  design.icon = "pencil"
  design.color = 5
  design.summary = "Arayüz tasarımları ve marka kimliği"
  w.save(.group(design))
  var campaign = Grouping("Pazarlama", parent: g.id)
  campaign.color = 3
  campaign.icon = "megaphone"
  campaign.summary = "İçerik takvimi ve sosyal medya"
  w.save(.group(campaign))
  var personal = Grouping("Kişisel")
  personal.icon = "house"
  personal.color = 6
  w.save(.group(personal))
  w.save(.group(h))
  for (index, title) in [
    "Veritabanı mimarisi", "Bildirimler", "Liste düzeni", "Tema seçenekleri",
    "Proje yönetim ekranı",
  ].enumerated() {
    var t = Todo(title, groupID: h.id)
    t.lane = ["queue", "done", "queue", "doing", "doing"][index]
    t.detail =
      [
        "Görevler ve projeler için veri modelini hazırla.", "Bildirim ayarlarını tamamla.",
        "Satır aralıklarını ve yazı boyutlarını gözden geçir.",
        "Açık ve koyu temalarda renkleri kontrol et.",
        "Projelerin listelendiği ve yönetildiği ana ekranı geliştir.",
      ][index]
    t.steps = [Step("Ekran bileşenlerini belirle"), Step("Formu oluştur")]
    t.priority = [3, 1, 2, 2, 3][index]
    t.steps[0].done = index > 0
    t.steps[1].done = t.done
    t.notes = "İlk sürümde proje oluşturma ve düzenleme işlemlerine öncelik ver."
    t.due = Date()
    w.save(.task(t))
  }
  if overview {
    for (i, title) in ["Renk paleti", "Ana sayfa tasarımı", "Kampanya planı", "İçerik takvimi"]
      .enumerated()
    {
      var t = Todo(title, groupID: i < 2 ? design.id : campaign.id)
      t.lane = ["done", "doing", "queue", "done"][i]
      t.due = Calendar.current.date(byAdding: .day, value: i, to: Date())
      w.save(.task(t))
    }
    w.navigate(.group(g.id))
  }
  if !overview {
    var themed = h
    themed.color = Theme.follow
    w.save(.group(themed))
  }
  let view = NSHostingView(
    rootView: Root().environment(w).environment(\.locale, w.locale).modifier(
      ThemeModifier(preferences: w.appearance)
    ).environment(\.colorScheme, overview ? .light : .dark).frame(
      width: 1380, height: 820))
  view.frame = NSRect(x: 0, y: 0, width: 1380, height: 820)
  view.layoutSubtreeIfNeeded()
  let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
  view.cacheDisplay(in: view.bounds, to: bitmap)
  if let path = ProcessInfo.processInfo.environment[
    overview ? "DOTODAY_OVERVIEW" : "DOTODAY_PREVIEW"]
  {
    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }
  #expect(bitmap.pixelsWide >= 1380)
}
