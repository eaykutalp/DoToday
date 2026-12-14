import Foundation
import GRDB

// File changes are serialized on the same queue as the SQLite transaction.
// Keep old paths until commit. On rollback discard only newly created files.
final class AttachmentStorage {
  private let root: URL
  private let fm = FileManager.default
  private var created: [URL] = []
  private var retired: [URL] = []

  init(_ folder: URL) {
    root = folder.appendingPathComponent("Attachments", isDirectory: true)
  }

  func finish(committed: Bool) throws {
    for url in committed ? retired : created {
      guard try type(url) == .typeRegular else { continue }
      guard unlink(url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      var parent = url.deletingLastPathComponent()
      // rmdir only succeeds on empty directories, preserving unrelated Finder files.
      while parent.path != root.path && parent.path.hasPrefix(root.path + "/") {
        guard rmdir(parent.path) == 0 else { break }
        parent = parent.deletingLastPathComponent()
      }
    }
  }

  private func type(_ url: URL) throws -> FileAttributeType? {
    do { return try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType } catch let
      error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
    { return nil }
  }

  private func directory(_ parts: [String], create: Bool) throws -> URL {
    var url = root
    for part in [""] + parts {
      if !part.isEmpty {
        guard part != ".", part != "..", !part.contains("/"), !part.contains("\0") else {
          throw VaultError.invalid
        }
        url.appendPathComponent(part, isDirectory: true)
      }
      if let kind = try type(url) {
        guard kind == .typeDirectory else { throw VaultError.invalid }
      } else if create {
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
      }
    }
    return url
  }

  func location(_ file: Attachment) throws -> URL {
    let components = file.path.components(separatedBy: "/")
    guard components.count >= 3, !components.contains(""), let name = components.last,
      name != ".", name != "..", !file.path.contains("\0")
    else { throw VaultError.invalid }
    let url = try directory(Array(components.dropLast()), create: false).appendingPathComponent(
      name)
    if let kind = try type(url), kind != .typeRegular { throw VaultError.invalid }
    return url
  }

  private func safeName(_ raw: String, limit: Int = 100) -> String {
    let text = raw.components(
      separatedBy: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
    )
    .joined(separator: "-").trimmingCharacters(
      in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    var result = ""
    for c in text {
      if result.utf8.count + c.utf8.count > limit { break }
      result.append(c)
    }
    return result.isEmpty ? "Dosya" : result
  }

  // Keep each owner's folder stable even when two siblings have the same name.
  private func component(_ db: Database, id: String, parent: String, name: String) throws -> String
  {
    let base = safeName(name)
    if let current = try String.fetchOne(
      db, sql: "SELECT component FROM fileFolder WHERE id=? AND parent=? AND base=?",
      arguments: [id, parent, base])
    {
      return current
    }
    var candidate = base
    var n = 2
    while try ["projesiz", "proje ekleri"].contains(candidate.lowercased())
      || (Bool.fetchOne(
        db, sql: "SELECT EXISTS(SELECT 1 FROM fileFolder WHERE parent=? AND component=? AND id<>?)",
        arguments: [parent, candidate, id]) == true)
    {
      candidate = "\(base) (\(n))"
      n += 1
    }
    try db.execute(
      sql:
        "INSERT INTO fileFolder VALUES (?,?,?,?) ON CONFLICT(id) DO UPDATE SET parent=excluded.parent,base=excluded.base,component=excluded.component",
      arguments: [id, parent, base, candidate])
    return candidate
  }

  private func folders(_ db: Database, todo: String?, project: String?) throws -> [String] {
    var current = project
    var last: String?
    if let todo {
      guard
        let row = try Row.fetchOne(
          db, sql: "SELECT title,groupID FROM todo WHERE id=?", arguments: [todo])
      else { throw VaultError.invalid }
      current = row["groupID"]
      last = try component(
        db, id: "t:" + todo, parent: current ?? "@unassigned", name: row["title"])
    }
    var result: [String] = []
    var seen = Set<String>()
    while let id = current {
      guard seen.insert(id).inserted, let group = try Grouping.fetchOne(db, key: id) else {
        throw VaultError.invalid
      }
      result.append(
        try component(db, id: "g:" + id, parent: group.parent ?? "@root", name: group.name))
      current = group.parent
    }
    if result.isEmpty { result = ["Projesiz"] }
    return Array(result.reversed()) + [last ?? "Proje Ekleri"]
  }

  private func destination(_ db: Database, folders: [String], name: String) throws -> (URL, String)
  {
    let dir = try directory(folders, create: true)
    let original = name as NSString
    let suffix = original.pathExtension
    let clean: String
    if !suffix.isEmpty && suffix.utf8.count <= 24 {
      clean =
        safeName(original.deletingPathExtension, limit: 210) + "." + safeName(suffix, limit: 24)
    } else {
      clean = safeName(name, limit: 210)
    }
    let ext = (clean as NSString).pathExtension
    let stem = (clean as NSString).deletingPathExtension
    var n = 1
    while true {
      let filename = n == 1 ? clean : "\(stem) (\(n))" + (ext.isEmpty ? "" : "." + ext)
      let path = (folders + [filename]).joined(separator: "/")
      let url = dir.appendingPathComponent(filename)
      if try type(url) == nil,
        try String.fetchOne(db, sql: "SELECT id FROM vaultFile WHERE path=?", arguments: [path])
          == nil
      {
        return (url, path)
      }
      n += 1
    }
  }

  func add(
    _ db: Database, id: String = UUID().uuidString, name: String, todo: String?, project: String?,
    write: (URL) throws -> Void
  ) throws {
    let parts = try folders(db, todo: todo, project: project)
    let (target, path) = try destination(db, folders: parts, name: name)
    try write(target)
    created.append(target)
    try db.execute(
      sql: "INSERT INTO vaultFile(id,name,todoID,projectID,path) VALUES (?,?,?,?,?)",
      arguments: [id, target.lastPathComponent, todo, project, path])
  }

  func copy(
    _ db: Database, from url: URL, todo: String?, project: String?, id: String = UUID().uuidString
  ) throws {
    guard try type(url) == .typeRegular else { throw CocoaError(.fileReadUnsupportedScheme) }
    try add(db, id: id, name: url.lastPathComponent, todo: todo, project: project) {
      try fm.copyItem(at: url, to: $0)
    }
  }

  func relocate(_ db: Database, files: [Attachment]) throws {
    for file in files {
      let parts = try folders(db, todo: file.todoID, project: file.projectID)
      guard (file.path as NSString).deletingLastPathComponent != parts.joined(separator: "/") else {
        continue
      }
      let source = try location(file)
      if try type(source) == nil { continue }
      let (target, path) = try destination(db, folders: parts, name: file.name)
      // Hard links keep an open document attached to its inode during a rename.
      do { try fm.linkItem(at: source, to: target) } catch {
        try fm.copyItem(at: source, to: target)
      }
      created.append(target)
      retired.append(source)
      try db.execute(
        sql: "UPDATE vaultFile SET path=?,name=? WHERE id=?",
        arguments: [path, target.lastPathComponent, file.id])
    }
  }

  func discard(_ files: [Attachment]) throws {
    for file in files { retired.append(try location(file)) }
  }

  func migrate(_ db: Database) throws -> Bool {
    guard try Int.fetchOne(db, sql: "PRAGMA user_version") == 2 else { return false }
    try db.execute(
      sql: """
        CREATE TABLE vaultFile (
          id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL,
          todoID TEXT REFERENCES todo ON DELETE CASCADE,
          projectID TEXT REFERENCES grouping ON DELETE CASCADE,
          path TEXT NOT NULL UNIQUE, CHECK ((todoID IS NULL) <> (projectID IS NULL)));
        CREATE INDEX taskFiles ON vaultFile(todoID);
        CREATE INDEX projectFiles ON vaultFile(projectID);
        CREATE TABLE fileFolder (
          id TEXT PRIMARY KEY NOT NULL, parent TEXT NOT NULL, base TEXT NOT NULL,
          component TEXT COLLATE NOCASE NOT NULL, UNIQUE(parent,component));
        CREATE TRIGGER removeTaskFolder AFTER DELETE ON todo BEGIN
          DELETE FROM fileFolder WHERE id='t:'||OLD.id;
        END;
        CREATE TRIGGER removeGroupFolder AFTER DELETE ON grouping BEGIN
          DELETE FROM fileFolder WHERE id='g:'||OLD.id;
        END;
        """)
    for (table, owner) in [("attachment", "todoID"), ("projectAttachment", "projectID")] {
      let cursor = try Row.fetchCursor(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
      while let row = try cursor.next() {
        let data: Data = row["content"]
        let ownerID: String = row[owner]
        try add(
          db, id: row["id"], name: row["name"], todo: owner == "todoID" ? ownerID : nil,
          project: owner == "projectID" ? ownerID : nil
        ) { url in
          try data.write(to: url, options: .withoutOverwriting)
          guard try Data(contentsOf: url, options: .mappedIfSafe) == data else {
            throw CocoaError(.fileReadCorruptFile)
          }
        }
      }
    }
    try db.execute(
      sql: "DROP TABLE attachment; DROP TABLE projectAttachment; PRAGMA user_version=3;")
    return !created.isEmpty
  }
}
