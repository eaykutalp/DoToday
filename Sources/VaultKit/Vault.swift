import Foundation
import GRDB

package final class Vault: Sendable {
  package let folder: URL
  let queue: DatabaseQueue
  private static let marker = 1_146_376_004

  package init(folder: URL, create: Bool) throws {
    self.folder = folder
    let url = folder.appendingPathComponent("DoToday.sqlite")
    if create {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      do { try Data().write(to: url, options: .withoutOverwriting) } catch
        where FileManager.default.fileExists(atPath: url.path)
      { throw VaultError.occupied }
    } else if !FileManager.default.fileExists(atPath: url.path) {
      throw VaultError.invalid
    }
    var config = Configuration()
    config.busyMode = .timeout(3)
    config.prepareDatabase { db in
      try db.execute(sql: "PRAGMA secure_delete = ON")
    }
    let connection = try DatabaseQueue(path: url.path, configuration: config)
    if !create {
      try connection.read { db in
        guard try Int.fetchOne(db, sql: "PRAGMA application_id") == Self.marker,
          let version = try Int.fetchOne(db, sql: "PRAGMA user_version"), (1...5).contains(version)
        else { throw VaultError.invalid }
      }
    } else {
      try connection.write { db in
        try db.execute(
          sql: """
            PRAGMA application_id = \(Self.marker);
            PRAGMA user_version = 1;
            CREATE TABLE grouping (
                id TEXT PRIMARY KEY NOT NULL, parent TEXT REFERENCES grouping ON DELETE CASCADE,
                name TEXT NOT NULL, summary TEXT NOT NULL, icon TEXT NOT NULL, color INTEGER, position INTEGER);
            CREATE INDEX children ON grouping(parent);
            CREATE TABLE lane (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, color INTEGER, position INTEGER);
            CREATE TABLE todo (
                id TEXT PRIMARY KEY NOT NULL, groupID TEXT REFERENCES grouping ON DELETE CASCADE,
                title TEXT NOT NULL, detail TEXT, lane TEXT NOT NULL REFERENCES lane,
                priority INTEGER, tags TEXT, due DATETIME, steps TEXT, notes TEXT, frequency TEXT,
                favorite INTEGER, position INTEGER, successor TEXT);
            CREATE INDEX membership ON todo(groupID);
            CREATE INDEX status ON todo(lane);
            CREATE TABLE attachment (
                id TEXT PRIMARY KEY NOT NULL, todoID TEXT NOT NULL REFERENCES todo ON DELETE CASCADE,
                name TEXT NOT NULL, content BLOB NOT NULL);
            CREATE INDEX owner ON attachment(todoID);
            INSERT INTO lane VALUES ('queue','',1,0),('doing','',0,1),('done','',2,2);
            """)
      }
    }
    // Version 2 is additive. Existing task attachments stay in place.
    try connection.write { db in
      if try Int.fetchOne(db, sql: "PRAGMA user_version") == 1 {
        try db.execute(
          sql: """
            ALTER TABLE grouping ADD COLUMN notes TEXT NOT NULL DEFAULT '';
            CREATE TABLE projectAttachment (
              id TEXT PRIMARY KEY NOT NULL, projectID TEXT NOT NULL REFERENCES grouping ON DELETE CASCADE,
              name TEXT NOT NULL, content BLOB NOT NULL);
            CREATE INDEX projectOwner ON projectAttachment(projectID);
            PRAGMA user_version = 2;
            """)
      }
    }
    queue = connection
    let migratedFiles = try writeFiles { db, storage in try storage.migrate(db) }
    try migratePlanning()
    try flattenCategories()
    if migratedFiles {
      // Optional compaction only after the verified copies and schema changes have committed.
      try? queue.writeWithoutTransaction { try $0.execute(sql: "VACUUM") }
    }
  }

  // Resolve paths using the original tree before changing any parent IDs.
  private func flattenCategories() throws {
    try writeFiles { db, storage in
      guard try Int.fetchOne(db, sql: "PRAGMA user_version") == 4 else { return }
      let groups = try Grouping.fetchAll(db)
      let index = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
      var changed = false
      for category in groups {
        guard var parent = category.parent else { continue }
        var seen: Set<String> = [category.id]
        while let next = index[parent]?.parent {
          guard seen.insert(parent).inserted else { throw VaultError.invalid }
          parent = next
        }
        guard parent != category.parent else { continue }
        try db.execute(
          sql: "UPDATE grouping SET parent=? WHERE id=?", arguments: [parent, category.id])
        changed = true
      }
      if changed {
        let files = try Attachment.fetchAll(db, sql: "SELECT * FROM vaultFile")
        try storage.relocate(db, files: files)
      }
      try db.execute(sql: "PRAGMA user_version=5")
    }
  }

  func writeFiles<T>(_ work: (Database, AttachmentStorage) throws -> T) throws -> T {
    try queue.writeWithoutTransaction { db in
      let storage = AttachmentStorage(folder)
      var result: T?
      do {
        try db.inTransaction {
          result = try work(db, storage)
          return .commit
        }
      } catch {
        try? storage.finish(committed: false)
        throw error
      }
      try storage.finish(committed: true)
      return result!
    }
  }

  private func owned(_ db: Database, group: String) throws -> [Attachment] {
    try Attachment.fetchAll(
      db,
      sql: """
        WITH RECURSIVE tree(id) AS (
          SELECT ? UNION SELECT g.id FROM grouping g JOIN tree ON g.parent=tree.id
        )
        SELECT * FROM vaultFile WHERE projectID IN tree
          OR todoID IN (SELECT id FROM todo WHERE groupID IN tree)
        """, arguments: [group])
  }
  private func owned(_ db: Database, task: String) throws -> [Attachment] {
    try Attachment.fetchAll(db, sql: "SELECT * FROM vaultFile WHERE todoID=?", arguments: [task])
  }

  package func all<T: Entry>(_ type: T.Type) throws -> [T] {
    try queue.read { try T.order(Column("position"), Column("rowid")).fetchAll($0) }
  }

  private func requireCategory(_ db: Database, _ task: Todo) throws {
    guard let id = task.groupID,
      try Bool.fetchOne(
        db, sql: "SELECT parent IS NOT NULL FROM grouping WHERE id=?", arguments: [id]) == true
    else {
      throw VaultError.categoryRequired
    }
  }

  package func save<T: Entry>(_ record: T) throws {
    try writeFiles { db, storage in
      var affected: [Attachment] = []
      if let g = record as? Grouping {
        if let parent = g.parent {
          guard let project = try Grouping.fetchOne(db, key: parent), project.parent == nil else {
            throw VaultError.invalidParent
          }
        }
        if let old = try Grouping.fetchOne(db, key: g.id) {
          guard old.parent == g.parent else { throw VaultError.invalidParent }
          if old.name != g.name { affected = try owned(db, group: g.id) }
        }
      }
      if let t = record as? Todo {
        try requireCategory(db, t)
        affected = try owned(db, task: t.id)
      }
      try record.save(db)
      try storage.relocate(db, files: affected)
    }
  }

  package func reorder<T: Entry>(_ ordered: [T]) throws {
    try queue.write { db in
      for (index, record) in ordered.enumerated() where record.position != index {
        try db.execute(
          sql: "UPDATE \(T.databaseTableName) SET position = ? WHERE id = ?",
          arguments: [index, record.id])
      }
    }
  }

  package func change(_ task: Todo, calendar: Calendar = .current) throws -> Todo? {
    try writeFiles { db, storage in
      var item = task
      let old = try Row.fetchOne(
        db, sql: "SELECT title,groupID FROM todo WHERE id=?", arguments: [task.id])
      // Legacy tasks can still be read and edited until a category is assigned.
      if (old?["groupID"] as String?) != task.groupID { try requireCategory(db, task) }
      let moved =
        (old?["title"] as String?) != task.title || (old?["groupID"] as String?) != task.groupID
      var next: Todo?
      if task.done, task.successor == nil, let unit = task.frequency.component,
        let date = calendar.date(byAdding: unit, value: 1, to: task.due ?? Date())
      {
        var copy = task
        copy.id = UUID().uuidString
        copy.due = date
        copy.reminder = task.reminder.flatMap { calendar.date(byAdding: unit, value: 1, to: $0) }
        copy.lane = "queue"
        copy.successor = nil
        copy.steps = task.steps.map { Step($0.name) }
        copy.position = (try Int.fetchOne(db, sql: "SELECT MAX(position) FROM todo") ?? 0) + 1
        try requireCategory(db, copy)
        try copy.insert(db)
        for file in try owned(db, task: task.id) {
          try storage.copy(db, from: storage.location(file), todo: copy.id, project: nil)
        }
        item.successor = copy.id
        next = copy
      }
      try item.update(db)
      if moved { try storage.relocate(db, files: owned(db, task: task.id)) }
      return next
    }
  }

  package func delete<T: Entry>(_ record: T) throws {
    try writeFiles { db, storage in
      if record is Grouping { try storage.discard(owned(db, group: record.id)) }
      if record is Todo { try storage.discard(owned(db, task: record.id)) }
      if record is Lane {
        guard !["queue", "doing", "done"].contains(record.id) else {
          throw VaultError.protectedLane
        }
        try db.execute(sql: "UPDATE todo SET lane = 'queue' WHERE lane = ?", arguments: [record.id])
      }
      _ = try record.delete(db)
    }
  }

  package func attachments() throws -> [Attachment] {
    try queue.read { try Attachment.fetchAll($0, sql: "SELECT * FROM vaultFile ORDER BY rowid") }
  }

  package func attach(_ url: URL, to id: String, project: Bool = false) throws {
    try attach([url], to: id, project: project)
  }

  package func attach(_ urls: [URL], to id: String, project: Bool = false) throws {
    try writeFiles { db, storage in
      try copyAttachments(urls, to: id, project: project, db: db, storage: storage)
    }
  }

  // A failed file copy rolls back the task and every file in this batch.
  package func insertTask(_ task: Todo, attachments: [URL]) throws -> [Attachment] {
    try writeFiles { db, storage in
      try requireCategory(db, task)
      try task.insert(db)
      try copyAttachments(attachments, to: task.id, project: false, db: db, storage: storage)
      return try owned(db, task: task.id)
    }
  }

  private func copyAttachments(
    _ urls: [URL], to id: String, project: Bool, db: Database, storage: AttachmentStorage
  ) throws {
    for url in urls {
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
      }
      try storage.copy(db, from: url, todo: project ? nil : id, project: project ? id : nil)
    }
  }

  package func fileURL(_ file: Attachment) throws -> URL {
    try queue.read { db in
      guard
        let current = try Attachment.fetchOne(
          db, sql: "SELECT * FROM vaultFile WHERE id=?", arguments: [file.id])
      else { throw CocoaError(.fileNoSuchFile) }
      let url = try AttachmentStorage(folder).location(current)
      guard FileManager.default.fileExists(atPath: url.path) else {
        throw CocoaError(.fileNoSuchFile)
      }
      return url
    }
  }

  package func export(_ file: Attachment, to url: URL) throws {
    let source = try fileURL(file)
    if source.standardizedFileURL == url.standardizedFileURL { return }
    try Data(contentsOf: source, options: .mappedIfSafe).write(to: url, options: .atomic)
  }

  package func remove(_ file: Attachment) throws {
    try writeFiles { db, storage in
      if let current = try Attachment.fetchOne(
        db, sql: "SELECT * FROM vaultFile WHERE id=?", arguments: [file.id])
      {
        try storage.discard([current])
        try db.execute(sql: "DELETE FROM vaultFile WHERE id=?", arguments: [file.id])
      }
    }
  }
}
