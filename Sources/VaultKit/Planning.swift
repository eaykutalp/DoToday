import Foundation
import GRDB

package struct TaskTemplate: Entry {
  package var id = UUID().uuidString
  package var position = 0
  package var name: String
  package var title: String
  package var detail: String
  package var priority: Int
  package var tags: String
  package var checklist: [String]
  package var days: Int?
  package init(_ source: Todo) {
    name = source.title
    title = source.title
    detail = source.detail
    priority = source.priority
    tags = source.tags
    checklist = source.steps.map(\.name)
  }
  package func apply(to task: inout Todo, now: Date, calendar: Calendar) {
    task.title = title
    task.detail = detail
    task.priority = priority
    task.tags = tags
    task.steps = checklist.map(Step.init)
    if let days { task.due = calendar.date(byAdding: .day, value: days, to: now) }
  }
}

package enum DueFilter: String, Codable, CaseIterable, Sendable {
  case any, overdue, today, week, missing
  package func includes(_ due: Date?, now: Date, calendar: Calendar) -> Bool {
    switch self {
    case .any: true
    case .missing: due == nil
    case .overdue: due.map { $0 < calendar.startOfDay(for: now) } ?? false
    case .today: due.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    case .week: due.map { calendar.isDate($0, equalTo: now, toGranularity: .weekOfYear) } ?? false
    }
  }
}

package struct SavedView: Entry {
  package var id = UUID().uuidString
  package var position = 0
  package var projectID: String
  package var name = ""
  package var priority = -1
  package var hideDone = false
  package var tag = ""
  package var due = DueFilter.any
  package var layout = 0
  package init(projectID: String) { self.projectID = projectID }
}

package struct Dependency: Codable, FetchableRecord, PersistableRecord, Sendable, Hashable {
  package let taskID: String
  package let requiresID: String
  package init(_ task: String, _ requires: String) {
    taskID = task
    requiresID = requires
  }
}

extension Vault {
  func migratePlanning() throws {
    try queue.write { db in
      guard try Int.fetchOne(db, sql: "PRAGMA user_version") == 3 else { return }
      try db.execute(
        sql: """
          ALTER TABLE todo ADD COLUMN reminder DATETIME;
          ALTER TABLE todo ADD COLUMN privateReminder INTEGER;
          CREATE TABLE taskTemplate(id TEXT PRIMARY KEY, position INTEGER, name TEXT, title TEXT, detail TEXT,
              priority INTEGER, tags TEXT, checklist TEXT, days INTEGER);
          CREATE TABLE savedView(id TEXT PRIMARY KEY, position INTEGER, name TEXT,
              projectID TEXT NOT NULL REFERENCES grouping ON DELETE CASCADE,
              priority INTEGER, hideDone INTEGER, tag TEXT, due TEXT, layout INTEGER);
          CREATE TABLE dependency(taskID TEXT NOT NULL REFERENCES todo ON DELETE CASCADE,
              requiresID TEXT NOT NULL REFERENCES todo ON DELETE CASCADE,
              PRIMARY KEY(taskID,requiresID), CHECK(taskID<>requiresID));
          CREATE INDEX reverseDependency ON dependency(requiresID);
          PRAGMA user_version=4;
          """)
    }
  }
  package func dependencies() throws -> Set<Dependency> {
    try queue.read { try Set(Dependency.fetchAll($0)) }
  }
  package func link(_ edge: Dependency, add: Bool) throws {
    try queue.write { db in
      if !add {
        _ = try edge.delete(db)
        return
      }
      let valid = try Bool.fetchOne(
        db,
        sql: """
          WITH RECURSIVE ancestors(task,id,parent) AS (
            SELECT t.id,g.id,g.parent FROM todo t JOIN grouping g ON g.id=t.groupID WHERE t.id IN (?,?)
            UNION SELECT a.task,g.id,g.parent FROM ancestors a JOIN grouping g ON g.id=a.parent
          ), chain(id) AS (
            SELECT ? UNION SELECT requiresID FROM dependency JOIN chain ON taskID=chain.id
          )
          SELECT EXISTS(SELECT id FROM ancestors WHERE parent IS NULL GROUP BY id HAVING count(*)=2)
            AND NOT EXISTS(SELECT 1 FROM chain WHERE id=?)
          """, arguments: [edge.taskID, edge.requiresID, edge.requiresID, edge.taskID])
      guard valid == true else { throw VaultError.dependency }
      try edge.insert(db)
    }
  }
  package func reconnect(_ file: Attachment, source: URL) throws {
    try writeFiles { db, storage in
      guard
        let current = try Attachment.fetchOne(
          db, sql: "SELECT * FROM vaultFile WHERE id=?", arguments: [file.id]),
        !FileManager.default.fileExists(atPath: try storage.location(current).path)
      else { throw VaultError.invalid }
      try db.execute(sql: "DELETE FROM vaultFile WHERE id=?", arguments: [file.id])
      let access = source.startAccessingSecurityScopedResource()
      defer { if access { source.stopAccessingSecurityScopedResource() } }
      try storage.copy(
        db, from: source, todo: current.todoID, project: current.projectID, id: file.id)
    }
  }
}
