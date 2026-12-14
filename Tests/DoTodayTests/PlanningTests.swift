import SwiftUI
import Testing
import VaultKit

@testable import DoToday

@MainActor private func withPlan(_ body: (Workspace, Vault, Grouping, Todo, Todo) throws -> Void)
  throws
{
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let suite = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let w = Workspace(defaults: defaults)
  w.open(folder, create: true)
  let db = try #require(w.vault)
  let project = Grouping("Studio")
  let group = Grouping("SEO", parent: project.id)
  let sub = Grouping("Blog", parent: project.id)
  w.save(.group(project))
  w.save(.group(group))
  w.save(.group(sub))
  var a = Todo("Yayına hazırla", groupID: group.id)
  a.detail = "Metinleri düzenle"
  a.tags = "web, SEO"
  a.priority = 3
  a.notes = "private"
  a.steps = [Step("Kapak")]
  a.steps[0].done = true
  let b = Todo("Kapak tasarımı", groupID: sub.id)
  w.save(.task(a))
  w.save(.task(b))
  w.navigate(.group(project.id))
  try body(w, db, project, a, b)
}

@MainActor @Test func savedViewsAndTemplates() throws {
  try withPlan { w, db, p, a, b in
    var template = TaskTemplate(a)
    template.days = 3
    try db.save(template)
    var view = SavedView(projectID: p.id)
    view.name = "SEO"
    view.tag = "seo"
    view.priority = 3
    view.hideDone = true
    view.due = .missing
    try db.save(view)
    w.closeVault()
    w.open(db.folder, create: false)
    let saved = try #require(w.projectViews.first)
    w.apply(saved)
    #expect(w.visible.map(\.id) == [a.id])
    var draft = Todo("", groupID: b.groupID)
    let copy = try #require(w.templates.first)
    copy.apply(to: &draft, now: w.now, calendar: w.calendar)
    #expect(draft.groupID == b.groupID && draft.title == a.title && draft.notes.isEmpty)
    #expect(draft.steps.count == 1 && !draft.steps[0].done && draft.steps[0].id != a.steps[0].id)
    #expect(draft.due == w.calendar.date(byAdding: .day, value: 3, to: w.now))
    w.save(.task(draft))
    w.dueFilter = .week
    w.now = try #require(draft.due)
    #expect(w.visible.map(\.id) == [draft.id])
    w.now = try #require(w.calendar.date(byAdding: .day, value: 7, to: w.now))
    #expect(w.visible.isEmpty)
    w.clearFilters()
    #expect(w.visible.count == 3)
    w.delete(.group(p))
    #expect(w.views.isEmpty && w.templates.count == 1)
  }
}

@MainActor @Test func dependencyRules() throws {
  try withPlan { w, db, _, a, b in
    let c = Todo("Third", groupID: b.groupID)
    w.save(.task(c))
    w.link(a, b, add: true)
    w.link(b, c, add: true)
    #expect(w.related(a.id).first?.id == b.id)
    #expect(throws: VaultError.self) { try db.link(Dependency(c.id, a.id), add: true) }
    #expect(throws: VaultError.self) { try db.link(Dependency(a.id, a.id), add: true) }
    let project = Grouping("Other")
    let group = Grouping("Other", parent: project.id)
    let external = Todo("External", groupID: group.id)
    w.save(.group(project))
    w.save(.group(group))
    w.save(.task(external))
    #expect(throws: VaultError.self) { try db.link(Dependency(c.id, external.id), add: true) }
    w.binding(a, \.groupID).wrappedValue = group.id
    #expect(w.tasks.first?.groupID == a.groupID)
    w.toggle(b)
    #expect(!b.done && w.error != nil)
    var prerequisite = try #require(w.tasks.first(where: { $0.id == c.id }))
    prerequisite.lane = "done"
    w.update(prerequisite)
    w.toggle(b)
    #expect(w.related(a.id).first?.done == true)
    #expect(w.impact(.task(b)).contains(a.title))
    w.delete(.task(b))
    #expect(w.dependencies.isEmpty && w.tasks.count == 3)
  }
}

@MainActor @Test func reminderRoutingAndRepeat() throws {
  try withPlan { w, db, _, a, b in
    var item = a
    item.frequency = .weekly
    item.reminder = w.calendar.startOfDay(for: w.now).addingTimeInterval(3600)
    item.privateReminder = true
    item.lane = "done"
    w.update(item)
    let next = try #require(try db.all(Todo.self).last)
    #expect(next.id != b.id && next.privateReminder == true)
    #expect(
      next.reminder == w.calendar.date(byAdding: .day, value: 7, to: try #require(item.reminder)))
    w.reminderTarget = ReminderTarget(path: db.folder.path, id: next.id)
    w.routeReminder()
    #expect(w.active?.id == next.id && w.page.groupID == next.groupID)
    w.reminderTarget = ReminderTarget(path: "/different", id: a.id)
    w.routeReminder()
    #expect(w.reminderTarget?.id == a.id && w.active?.id == next.id)
    w.openReminder(w.reminderTarget!)
    #expect(w.vault === db && w.reminderTarget?.id == a.id)
  }
}

@MainActor @Test func libraryAndRelink() throws {
  _ = NSApplication.shared
  try withPlan { w, db, p, a, b in
    let source = db.folder.appendingPathComponent("logo.txt")
    try Data("logo".utf8).write(to: source)
    try db.attach(source, to: a.id)
    try db.attach(source, to: b.id)
    try db.attach(source, to: p.id, project: true)
    let file = try #require(try db.attachments().first)
    #expect(throws: VaultError.self) { try db.reconnect(file, source: source) }
    try FileManager.default.removeItem(at: db.fileURL(file))
    #expect(throws: (any Error).self) {
      try db.reconnect(file, source: db.folder.appendingPathComponent("missing"))
    }
    try db.reconnect(file, source: source)
    #expect(try Data(contentsOf: db.fileURL(file)) == Data("logo".utf8))
    w.files = try db.attachments()
    #expect(w.files.count == 3)
    w.selectTab(.files)
    w.selected = a.id
    w.link(a, b, add: true)
    let view = NSHostingView(
      rootView: Root().environment(w).modifier(ThemeModifier(preferences: w.appearance)).frame(
        width: 1180, height: 720))
    view.frame = NSRect(x: 0, y: 0, width: 1180, height: 720)
    view.layoutSubtreeIfNeeded()
    #expect(view.bounds.width == 1180)
    if let path = ProcessInfo.processInfo.environment["DT_FILES"] {
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
  }
}
