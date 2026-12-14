import SwiftUI
import Testing
import VaultKit

@testable import DoToday

@MainActor @Test func draftFilesCommitTogether() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let w = Workspace()
  let db = try Vault(folder: folder, create: true)
  w.vault = db
  let project = Grouping("Studio")
  let category = Grouping("Design", parent: project.id)
  let other = Grouping("Web", parent: project.id)
  w.save(.group(project))
  w.save(.group(category))
  w.save(.group(other))
  w.navigate(.group(category.id))
  w.newTask()
  let a = folder.appendingPathComponent("logo.png")
  let b = folder.appendingPathComponent("brief.txt")
  try Data([1, 2, 3]).write(to: a)
  try Data("brief".utf8).write(to: b)
  var pending = DraftFiles()
  let accepted = pending.add([a, b, a])
  #expect(accepted)
  #expect(pending.urls == [a, b])
  pending.remove(a)
  #expect(pending.urls == [b])
  w.editor = nil
  #expect(try db.all(Todo.self).isEmpty)
  #expect(
    !FileManager.default.fileExists(atPath: folder.appendingPathComponent("Attachments").path))

  w.newTask(lane: "doing")
  guard case .task(var draft) = w.editor else {
    Issue.record("No draft")
    return
  }
  draft.title = "Launch"
  draft.priority = 3
  draft.groupID = other.id
  draft.tags = "web"
  do {
    try await w.createTask(draft, attachments: [a, folder.appendingPathComponent("missing.pdf")])
    Issue.record("Expected failed file copy")
  } catch {
    #expect(w.editor?.id == draft.id)
    #expect(w.tasks.isEmpty && w.files.isEmpty)
    #expect(try db.all(Todo.self).isEmpty)
    #expect(try db.attachments().isEmpty)
    #expect(
      !FileManager.default.fileExists(
        atPath: folder.appendingPathComponent("Attachments/Studio/Web/Launch/logo.png").path))
  }
  try await w.createTask(draft, attachments: [a, b])
  #expect(w.editor == nil && w.selected == draft.id)
  #expect(w.page == .group(other.id))
  #expect(w.files.map(\.path) == ["Studio/Web/Launch/logo.png", "Studio/Web/Launch/brief.txt"])
  let reopened = try Vault(folder: folder, create: false)
  #expect(try reopened.all(Todo.self) == [draft])
  #expect(try reopened.attachments().count == 2)
}

@MainActor @Test func draftLayout() throws {
  _ = NSApplication.shared
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let w = Workspace()
  w.lanes = [Lane("", id: "queue"), Lane("", id: "doing"), Lane("", id: "done")]
  let project = Grouping("Studio")
  let category = Grouping("Web", parent: project.id)
  w.groups = [project, category]
  w.navigate(.group(category.id))
  var task = Todo("Ana sayfa tasarımını hazırla", groupID: category.id)
  task.detail = "Yeni logo ve marka renklerini kullan."
  task.priority = 3
  task.tags = "tasarım, web"
  var pending = DraftFiles()
  for name in ["logo.svg", "Marka rehberi.pdf"] {
    let url = folder.appendingPathComponent(name)
    try Data(count: 16840).write(to: url)
    _ = pending.add([url])
  }
  let view = NSHostingView(
    rootView: NewTaskSheet(task: task, files: pending).environment(w)
      .modifier(ThemeModifier(preferences: Appearance(accent: 0xD75A35))).environment(
        \.colorScheme, .light))
  view.frame = NSRect(origin: .zero, size: view.fittingSize)
  view.layoutSubtreeIfNeeded()
  #expect(view.bounds.width == 490 && view.bounds.height < 600)
  if let path = ProcessInfo.processInfo.environment["DOTODAY_DRAFT"] {
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }
}

@MainActor @Test func fullHeightDividers() throws {
  _ = NSApplication.shared
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let w = Workspace()
  w.vault = try Vault(folder: folder, create: true)
  let project = Grouping("Studio")
  let category = Grouping("Design", parent: project.id)
  w.save(.group(project))
  w.save(.group(category))
  w.navigate(.group(category.id))
  w.save(.task(Todo("Logo", groupID: category.id)))
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1320, height: 720),
    styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
  window.titlebarAppearsTransparent = true
  window.titleVisibility = .hidden
  window.isReleasedWhenClosed = false
  defer { window.close() }
  let view = NSHostingView(
    rootView: Root().environment(w).modifier(ThemeModifier(preferences: Appearance())).environment(
      \.colorScheme, .light))
  window.contentView = view
  view.layoutSubtreeIfNeeded()
  let area = NSRect(
    x: 0, y: view.isFlipped ? 0 : view.bounds.height - 80, width: view.bounds.width, height: 80)
  let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: area))
  view.cacheDisplay(in: area, to: bitmap)
  if let path = ProcessInfo.processInfo.environment["DOTODAY_PANEL"] {
    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }
  let scale = CGFloat(bitmap.pixelsWide) / area.width
  func red(_ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
    try #require(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.deviceRGB))
      .redComponent
  }
  #expect(view.safeAreaInsets.top > 0)
  for x in [222, area.width - 331] {
    for y: CGFloat in [2, 50] {
      #expect(try red(x + 3, y) - red(x, y) > 0.04)
    }
  }
}
