import Foundation
import SQLite3
import Testing
import VaultKit

private func fixture(_ body: (Vault, URL) throws -> Void) throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  try body(Vault(folder: folder, create: true), folder)
}

private func makeCategory(_ vault: Vault) throws -> String {
  let p = Grouping("Work")
  let c = Grouping("Design", parent: p.id)
  try vault.save(p)
  try vault.save(c)
  return c.id
}

@Test func independentStores() throws {
  try fixture { db, url in
    let task = Todo("İlk", groupID: try makeCategory(db))
    try db.save(task)
    #expect(throws: VaultError.self) { try Vault(folder: url, create: true) }
    let other = try Vault(folder: url.appendingPathComponent("other"), create: true)
    #expect(try other.all(Todo.self).isEmpty)
    #expect(try Vault(folder: url, create: false).all(Todo.self) == [task])
    #expect(throws: VaultError.self) {
      try Vault(folder: url.appendingPathComponent("invalid"), create: false)
    }
  }
}

@Test func cascadeAndFiles() throws {
  try fixture { db, url in
    let root = Grouping("Proje")
    let heading = Grouping("Başlık", parent: root.id)
    let child = Grouping("Web", parent: root.id)
    for group in [root, heading, child] { try db.save(group) }
    let task = Todo("İş", groupID: child.id)
    try db.save(task)
    let input = url.appendingPathComponent("test.txt")
    let output = url.appendingPathComponent("copy.txt")
    let data = Data("örnek".utf8)
    try data.write(to: input)
    try db.attach(input, to: task.id)
    try FileManager.default.removeItem(at: input)
    let file = try #require(db.attachments().first)
    try db.export(file, to: output)
    #expect(try Data(contentsOf: output) == data)
    try db.delete(root)
    #expect(try db.attachments().isEmpty)
    #expect(try db.all(Todo.self).isEmpty)
    #expect(try db.all(Grouping.self).isEmpty)
  }
}

@Test func recurrence() throws {
  try fixture { db, _ in
    var task = Todo("Toplantı", groupID: try makeCategory(db))
    task.frequency = .weekly
    task.due = Date(timeIntervalSince1970: 1_700_000_000)
    task.steps = [Step("Hazırlık")]
    task.steps[0].done = true
    try db.save(task)
    task.lane = "done"
    let next = try #require(try db.change(task))
    #expect(next.due == Calendar.current.date(byAdding: .day, value: 7, to: task.due!))
    #expect(!next.steps[0].done && !next.done)
    var original = try #require(db.all(Todo.self).first)
    original.lane = "queue"
    _ = try db.change(original)
    original.lane = "done"
    #expect(try db.change(original) == nil)
    #expect(try db.all(Todo.self).count == 2)
  }
}

@Test func reorderAndLanes() throws {
  try fixture { db, _ in
    let lane = Lane("Review")
    try db.save(lane)
    let category = try makeCategory(db)
    var a = Todo("A", groupID: category)
    a.lane = lane.id
    var b = Todo("B", groupID: category)
    b.position = 1
    try db.save(a)
    try db.save(b)
    try db.reorder([b, a])
    try db.delete(lane)
    let rows = try db.all(Todo.self)
    #expect(rows.map(\.title) == ["B", "A"])
    #expect(rows.last?.lane == "queue")
    try db.delete(a)
    #expect(try db.all(Todo.self).count == 1)
  }
}

@Test func projectNotesAndFiles() throws {
  try fixture { db, url in
    var project = Grouping("Studio")
    project.notes = "Design https://example.org"
    try db.save(project)
    let item = Todo("A", groupID: try makeCategory(db))
    try db.save(item)
    let input = url.appendingPathComponent("file.txt")
    let bytes = Data("project file".utf8)
    try bytes.write(to: input)
    try db.attach(input, to: item.id)
    try db.attach(input, to: project.id, project: true)
    let reopened = try Vault(folder: url, create: false)
    #expect(try reopened.all(Grouping.self).contains(project))
    let files = try reopened.attachments()
    #expect(files.count == 2)
    let file = try #require(files.first { $0.projectID == project.id })
    let output = url.appendingPathComponent("copy.txt")
    try reopened.export(file, to: output)
    #expect(try Data(contentsOf: output) == bytes)
    try reopened.delete(project)
    #expect(try reopened.attachments().map(\.todoID) == [item.id])
  }
}

@Test(arguments: [1, 2]) func migratePopulatedVault(version: Int) throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let project = Grouping("Original")
  let category = Grouping("Category", parent: project.id)
  let task = Todo("Keep", groupID: category.id)
  let file = folder.appendingPathComponent("input.txt")
  do {
    let vault = try Vault(folder: folder, create: true)
    try vault.save(project)
    try vault.save(category)
    try vault.save(task)
    try Data("v1".utf8).write(to: file)
  }
  // Restore the previous schema while retaining the populated rows.
  var handle: OpaquePointer?
  try #require(
    sqlite3_open(folder.appendingPathComponent("DoToday.sqlite").path, &handle) == SQLITE_OK)
  do {
    defer { sqlite3_close(handle) }
    let schema = """
      DROP TABLE dependency;
      DROP TABLE savedView;
      DROP TABLE taskTemplate;
      ALTER TABLE todo DROP COLUMN reminder;
      ALTER TABLE todo DROP COLUMN privateReminder;
      DROP TRIGGER removeTaskFolder;
      DROP TRIGGER removeGroupFolder;
      DROP TABLE fileFolder;
      DROP TABLE vaultFile;
      CREATE TABLE attachment(id TEXT PRIMARY KEY, todoID TEXT, name TEXT, content BLOB);
      INSERT INTO attachment VALUES('old-task','\(task.id)','input.txt',x'7631');
      PRAGMA user_version=\(version);
      """
      + (version == 1
        ? "ALTER TABLE grouping DROP COLUMN notes;"
        : """
        CREATE TABLE projectAttachment(id TEXT PRIMARY KEY, projectID TEXT, name TEXT, content BLOB);
        INSERT INTO projectAttachment VALUES('old-project','\(project.id)','project.txt',x'7632');
        """)
    let result = sqlite3_exec(handle, schema, nil, nil, nil)
    try #require(result == SQLITE_OK)
  }
  if version == 2 {
    // Make the second write fail after the task file was already materialized.
    let projectRoot = folder.appendingPathComponent("Attachments/Original")
    try FileManager.default.createDirectory(at: projectRoot, withIntermediateDirectories: true)
    let obstacle = projectRoot.appendingPathComponent("Proje Ekleri")
    try Data("keep".utf8).write(to: obstacle)
    #expect(throws: VaultError.self) { try Vault(folder: folder, create: false) }
    #expect(
      !FileManager.default.fileExists(
        atPath: projectRoot.appendingPathComponent("Category/Keep/input.txt").path))
    #expect(try Data(contentsOf: obstacle) == Data("keep".utf8))
    try FileManager.default.removeItem(at: obstacle)
  }
  let upgraded = try Vault(folder: folder, create: false)
  #expect(try upgraded.all(Grouping.self) == [project, category])
  #expect(try upgraded.all(Todo.self) == [task])
  #expect(try upgraded.attachments().first?.todoID == task.id)
  try upgraded.attach(file, to: project.id, project: true)
  let files = try upgraded.attachments()
  #expect(files.count == version + 1)
  for file in files {
    let actual = try Data(contentsOf: upgraded.fileURL(file))
    #expect(actual == Data((file.id == "old-project" ? "v2" : "v1").utf8))
  }
}

@Test func attachmentTree() throws {
  try fixture { db, folder in
    var project = Grouping("Proje X")
    var category = Grouping("Tasarım", parent: project.id)
    let web = Grouping("Web", parent: project.id)
    for g in [project, category, web] { try db.save(g) }
    var task = Todo("Ana sayfa", groupID: category.id)
    try db.save(task)
    let source = folder.appendingPathComponent("logo.png")
    let bytes = Data([1, 2, 3])
    try bytes.write(to: source)
    try db.attach(source, to: task.id)
    try db.attach(source, to: task.id)
    try db.attach(source, to: project.id, project: true)
    let files = try db.attachments()
    let original = try db.fileURL(files[0])
    #expect(original.path.hasSuffix("/Attachments/Proje X/Tasarım/Ana sayfa/logo.png"))
    #expect(try db.fileURL(files[1]).lastPathComponent == "logo (2).png")
    #expect(try db.fileURL(files[2]).path.hasSuffix("/Proje X/Proje Ekleri/logo.png"))
    let unrelated = original.deletingLastPathComponent().appendingPathComponent("keep.txt")
    try bytes.write(to: unrelated)
    project.name = "New Project"
    try db.save(project)
    category.name = "Art"
    try db.save(category)
    #expect(try db.fileURL(files[0]).path.hasSuffix("/New Project/Art/Ana sayfa/logo.png"))
    #expect(!FileManager.default.fileExists(atPath: original.path))
    task.title = "Yeni"
    task.groupID = web.id
    _ = try db.change(task)
    let moved = try db.fileURL(files[0])
    #expect(moved.path.hasSuffix("/New Project/Web/Yeni/logo.png"))
    try db.remove(files[0])
    #expect(!FileManager.default.fileExists(atPath: moved.path))
    let other = try db.fileURL(files[1])
    try db.delete(project)
    #expect(!FileManager.default.fileExists(atPath: other.path))
    #expect(try Data(contentsOf: unrelated) == bytes)
    #expect(try Data(contentsOf: source) == bytes)
  }
}

@Test func recurringFileCopies() throws {
  try fixture { db, folder in
    var task = Todo("Review", groupID: try makeCategory(db))
    task.frequency = .daily
    try db.save(task)
    let input = folder.appendingPathComponent("test.txt")
    try Data([1]).write(to: input)
    try db.attach(input, to: task.id)
    task.lane = "done"
    let next = try db.change(task)
    let files = try db.attachments()
    #expect(files.count == 2)
    #expect(files[1].todoID == next?.id)
    let a = try db.fileURL(files[0])
    let b = try db.fileURL(files[1])
    #expect(a.path.hasSuffix("/Attachments/Work/Design/Review/test.txt"))
    #expect(b.path.hasSuffix("/Attachments/Work/Design/Review (2)/test.txt"))
    try Data([2]).write(to: a)
    try db.delete(task)
    #expect(try Data(contentsOf: b) == Data([1]))
  }
}

@Test func safePathsAndPortableVault() throws {
  try fixture { _, root in
    let source = root.appendingPathComponent("a.txt")
    try Data("keep".utf8).write(to: source)
    let a = root.appendingPathComponent("A")
    let b = root.appendingPathComponent("B")
    let project = Grouping("../Test")
    let category = Grouping("Art", parent: project.id)
    let task = Todo("..", groupID: category.id)
    do {
      let vault = try Vault(folder: a, create: true)
      try vault.save(project)
      try vault.save(category)
      try vault.save(task)
      let link = a.appendingPathComponent("Attachments")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
      #expect(throws: VaultError.self) { try vault.attach(source, to: task.id) }
      try FileManager.default.removeItem(at: link)
      try vault.attach(source, to: task.id)
    }
    try FileManager.default.moveItem(at: a, to: b)
    let reopened = try Vault(folder: b, create: false)
    let files = try reopened.attachments()
    let file = try #require(files.first)
    let managed = try reopened.fileURL(file)
    #expect(managed.path.hasPrefix(b.appendingPathComponent("Attachments").path + "/"))
    try Data("edited".utf8).write(to: managed)
    let export = root.appendingPathComponent("out.txt")
    try reopened.export(file, to: export)
    #expect(try Data(contentsOf: export) == Data("edited".utf8))
    #expect(try Data(contentsOf: source) == Data("keep".utf8))
  }
}

@Test func upgradeVersionThreeWithExistingFile() throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let project = Grouping("Website")
  let category = Grouping("SEO", parent: project.id)
  let task = Todo("Publish", groupID: category.id)
  do {
    let db = try Vault(folder: folder, create: true)
    try db.save(project)
    try db.save(category)
    try db.save(task)
    let source = folder.appendingPathComponent("report.txt")
    try Data("report".utf8).write(to: source)
    try db.attach(source, to: task.id)
  }
  do {
    var handle: OpaquePointer?
    try #require(
      sqlite3_open(folder.appendingPathComponent("DoToday.sqlite").path, &handle) == SQLITE_OK)
    defer { sqlite3_close(handle) }
    let sql = """
      DROP TABLE dependency;
      DROP TABLE savedView;
      DROP TABLE taskTemplate;
      ALTER TABLE todo DROP COLUMN reminder;
      ALTER TABLE todo DROP COLUMN privateReminder;
      PRAGMA user_version=3;
      """
    try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
  }
  let upgraded = try Vault(folder: folder, create: false)
  #expect(try upgraded.all(Todo.self) == [task])
  let file = try #require(try upgraded.attachments().first)
  #expect(try Data(contentsOf: upgraded.fileURL(file)) == Data("report".utf8))
  #expect(try upgraded.all(TaskTemplate.self).isEmpty)
  #expect(try upgraded.dependencies().isEmpty)
}

@Test func flattenLegacyCategories() throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let project = Grouping("Studio")
  let design = Grouping("Design", parent: project.id)
  let web = Grouping("Web", parent: project.id)
  let icons = Grouping("Icons", parent: project.id)
  let task = Todo("Logo", groupID: icons.id)
  let source = folder.appendingPathComponent("logo.txt")
  let flat = "Studio/Icons/Logo/logo.txt"
  let nested = "Studio/Design/Web/Icons/Logo/logo.txt"
  let base = folder.appendingPathComponent("Attachments")
  do {
    let db = try Vault(folder: folder, create: true)
    for item in [project, design, web, icons] { try db.save(item) }
    #expect(throws: VaultError.self) { try db.save(Grouping("Invalid", parent: design.id)) }
    try db.save(task)
    try Data("logo".utf8).write(to: source)
    try db.attach(source, to: task.id)
    let old = base.appendingPathComponent(nested)
    try FileManager.default.createDirectory(
      at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: base.appendingPathComponent(flat), to: old)
  }
  do {
    var handle: OpaquePointer?
    try #require(
      sqlite3_open(folder.appendingPathComponent("DoToday.sqlite").path, &handle) == SQLITE_OK)
    defer { sqlite3_close(handle) }
    let sql = """
      UPDATE grouping SET parent='\(design.id)' WHERE id='\(web.id)';
      UPDATE grouping SET parent='\(web.id)' WHERE id='\(icons.id)';
      UPDATE vaultFile SET path='\(nested)';
      PRAGMA user_version=4;
      """
    try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
  }
  for _ in 0..<2 {
    let vault = try Vault(folder: folder, create: false)
    #expect(try vault.all(Grouping.self) == [project, design, web, icons])
    #expect(try vault.all(Todo.self) == [task])
    let file = try #require(try vault.attachments().first)
    #expect(file.path == flat)
    #expect(try Data(contentsOf: vault.fileURL(file)) == Data("logo".utf8))
    #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent(nested).path))
  }
}
