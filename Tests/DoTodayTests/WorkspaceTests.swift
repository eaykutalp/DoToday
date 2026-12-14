import CoreTransferable
import Foundation
import Testing
import VaultKit

@testable import DoToday

@MainActor @Test func navigationAndSearch() throws {
  let w = Workspace()
  let root = Grouping("Agency")
  let child = Grouping("Development", parent: root.id)
  let leaf = Grouping("Mac", parent: root.id)
  w.groups = [leaf, child, root]
  var task = Todo("Database", groupID: leaf.id)
  task.tags = "review, local"
  task.due = w.now
  task.favorite = true
  var other = Todo("Call")
  other.due = w.calendar.date(byAdding: .day, value: 1, to: w.now)
  w.tasks = [other, task]
  w.navigate(.group(root.id))
  #expect(w.visible == [task])
  w.navigate(.search)
  #expect(w.visible == [other, task])
  w.unassignedOnly = true
  #expect(w.visible == [other])
  w.navigate(.search)
  for word in ["local", "Agency", "database"] {
    w.search = word
    #expect(w.visible == [task])
  }
}

@MainActor @Test func editsAndDrops() throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let w = Workspace()
  let db = try Vault(folder: folder, create: true)
  w.vault = db
  let project = Grouping("Work")
  let category = Grouping("Inbox", parent: project.id)
  w.save(.group(project))
  w.save(.group(category))
  let a = Todo("A", groupID: category.id)
  let b = Todo("B", groupID: category.id)
  w.save(.task(a))
  w.save(.task(b))
  w.binding(b, \.notes).wrappedValue = "note"
  w.binding(b, \.steps).wrappedValue = [Step("first")]
  #expect(w.drop(b.id, lane: "doing", target: a.id))
  let first = try #require(try db.all(Todo.self).first)
  #expect(first.notes == "note" && first.steps.count == 1 && first.lane == "doing")
  #expect(w.drop(b.id, date: w.now))
  #expect(w.tasks.first?.due == w.now)
  w.navigate(.search)
  w.search = "note"
  #expect(w.visible.first?.id == b.id)
  w.delete(.task(b))
  #expect(w.visible.isEmpty && w.error == nil)
}

@MainActor @Test func projectOverviewNavigationAndCounts() throws {
  let w = Workspace()
  let project = Grouping("Project")
  let section = Grouping("Design", parent: project.id)
  let sibling = Grouping("Icons", parent: project.id)
  let empty = Grouping("Ideas", parent: project.id)
  w.groups = [sibling, section, empty, project]
  var direct = Todo("Meeting", groupID: project.id)
  direct.due = Date().addingTimeInterval(3600)
  var a = Todo("Export", groupID: sibling.id)
  a.lane = "doing"
  a.due = Date()
  var b = Todo("Sketch", groupID: section.id)
  b.lane = "done"
  b.due = Date()
  w.tasks = [direct, a, b, Todo("Unrelated")]
  w.navigate(.group(project.id))
  #expect(w.projectTab == .overview)
  let stats = ProjectStats(root: project.id, groups: w.groups, items: w.visible)
  #expect(stats.total.total == 3)
  #expect(stats.total.finished == 1 && stats.total.doing == 1)
  #expect(stats.categories == [sibling, section, empty])
  #expect(stats.counts[section.id]?.fraction == 1 && stats.counts[sibling.id]?.doing == 1)
  #expect(stats.deadlines == [a, direct])
  w.showMode(.calendar)
  #expect(w.projectTab == .calendar)
  w.navigate(.group(section.id))
  #expect(w.mode == .board && w.project == nil)
  w.navigate(.group(project.id))
  w.selectTab(.tasks)
  #expect(w.mode == .list && w.visible.count == 3)
  w.hideDone = true
  w.selectTab(.overview)
  #expect(w.visible.count == 3)
}

@MainActor @Test func projectLandingAndCategoryDeletion() throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let suite = UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer {
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: folder)
  }
  let w = Workspace(defaults: defaults)
  w.open(folder, create: true)
  #expect(w.page == .start && w.error == nil)
  let project = Grouping("Studio")
  let category = Grouping("Design", parent: project.id)
  let child = Grouping("Logo", parent: project.id)
  w.save(.group(project))
  w.save(.group(category))
  w.save(.group(child))
  w.closeVault()
  w.open(folder, create: false)
  #expect(w.page == .group(project.id) && w.projectTab == .overview)
  w.navigate(.group(category.id))
  w.delete(.group(category))
  #expect(w.page == .group(project.id))
  #expect(w.group(child.id) != nil)
  w.delete(.group(project))
  #expect(w.page == .start)
  w.save(.task(Todo("Unassigned")))
  #expect(w.error != nil && w.tasks.isEmpty)
}

@MainActor @Test func requiredCategoryAndDroppedFiles() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let w = Workspace()
  let db = try Vault(folder: folder, create: true)
  w.vault = db
  let p = Grouping("Project")
  let other = Grouping("Other")
  let c = Grouping("Category", parent: p.id)
  let sibling = Grouping("Brand", parent: p.id)
  let unrelated = Grouping("Other category", parent: other.id)
  for group in [p, c, sibling, other, unrelated] { w.save(.group(group)) }
  w.navigate(.group(p.id))
  w.newTask()
  guard case .task(let draft) = w.editor else {
    Issue.record("Missing draft")
    return
  }
  #expect(draft.groupID == c.id && w.creationCategories.map(\.id) == [c.id, sibling.id])
  #expect(throws: VaultError.self) { try db.save(Todo("Invalid", groupID: p.id)) }
  w.navigate(.group(sibling.id))
  w.newTask(lane: "doing")
  guard case .task(var task) = w.editor else {
    Issue.record("Missing draft")
    return
  }
  #expect(task.groupID == sibling.id)
  task.title = "Logo"
  w.save(.task(task))
  var invalid = task
  invalid.groupID = p.id
  #expect(throws: VaultError.self) { try db.change(invalid) }
  let url = folder.appendingPathComponent("sample.txt")
  try Data("Hello".utf8).write(to: url)
  let operation = w.importFiles([url, url], owner: task.id)
  await operation?.value
  #expect(w.error == nil && w.importing.isEmpty)
  #expect(
    w.files.map(\.path) == [
      "Project/Brand/Logo/sample.txt", "Project/Brand/Logo/sample (2).txt",
    ])
  let otherTask = Todo("Draft", groupID: c.id)
  w.save(.task(otherTask))
  #expect(w.receive([.task(otherTask.id)], on: task, compact: false))
  #expect(w.tasks.first?.lane == "doing")
  #expect(w.receive([.file(url)], on: task, compact: true))
  while !w.importing.isEmpty { await Task.yield() }
  #expect(w.files.count == 3 && w.files.allSatisfy { $0.todoID == task.id })
  #expect(throws: Error.self) { try db.attach([url, folder], to: task.id) }
  #expect(try db.attachments().count == 3)
}

@Test func fileAndTaskTransfer() async throws {
  func decode(_ provider: NSItemProvider) async throws -> CardDrop {
    try await withCheckedThrowingContinuation { continuation in
      _ = provider.loadTransferable(type: CardDrop.self) { result in
        continuation.resume(with: result)
      }
    }
  }
  let url = URL(fileURLWithPath: "/tmp/Tasarım Örneği.pdf")
  let provider = NSItemProvider(object: url as NSURL)
  guard case .file(let file) = try await decode(provider) else {
    Issue.record("Not a file")
    return
  }
  #expect(file.path == url.path)
  let id = UUID().uuidString
  guard case .task(let received) = try await decode(NSItemProvider(object: id as NSString)) else {
    Issue.record("Not a task")
    return
  }
  #expect(received == id)
}
