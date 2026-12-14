import SwiftUI
import Testing
import VaultKit

@testable import DoToday

@MainActor @Test func quickSearchContextAndRanking() throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let w = Workspace()
  w.vault = try Vault(folder: folder, create: true)
  let podcast = Grouping("Signal Podcast")
  let production = Grouping("Production", parent: podcast.id)
  let art = Grouping("Artwork", parent: podcast.id)
  w.groups = [podcast, production, art]
  var cover = Todo("Cover", groupID: art.id)
  cover.notes = "For trailer"
  var mix = Todo("Mix the trailer", groupID: production.id)
  mix.steps = [Step("Fade music")]
  w.tasks = [cover, mix]
  w.navigate(.group(art.id))
  w.mode = .calendar
  w.hideDone = true
  w.selected = cover.id
  w.openSearch()
  #expect(w.searchPresented)
  #expect(w.matchingTasks(" trailer ") == [mix, cover])
  #expect(w.matchingTasks("Fade") == [mix])
  #expect(w.matchingTasks("Signal") == [cover, mix])
  #expect(w.matchingTasks("unknown").isEmpty)
  w.searchPresented = false
  #expect(w.mode == .calendar && w.page == .group(art.id))
  #expect(w.hideDone && w.selected == cover.id)
  w.collapsed.insert(podcast.id)
  w.openSearch()
  w.openResult(mix)
  #expect(!w.searchPresented && w.page == .group(production.id))
  #expect(w.active == mix && !w.collapsed.contains(podcast.id))
  #expect(!w.hideDone && w.visible == [mix])
}

@MainActor @Test func quickSearchFieldCommands() async throws {
  _ = NSApplication.shared
  let w = Workspace()
  let first = Todo("Trailer")
  let second = Todo("Trailer mix")
  w.tasks = [Todo("Unrelated"), first, second]
  w.searchPresented = true
  let window = NSWindow(
    contentRect: NSRect(x: -5000, y: -5000, width: 1000, height: 680),
    styleMask: [.titled], backing: .buffered, defer: false)
  defer { window.orderOut(nil) }
  let view = NSHostingView(rootView: QuickSearch().environment(w))
  window.contentView = view
  view.layoutSubtreeIfNeeded()
  try await Task.sleep(for: .milliseconds(150))
  let editor = try #require(window.firstResponder as? NSTextView)
  editor.insertText("Trailer", replacementRange: NSRange(location: NSNotFound, length: 0))
  try await Task.sleep(for: .milliseconds(100))
  editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
  try await Task.sleep(for: .milliseconds(80))
  editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
  #expect(w.selected == second.id)
  #expect(!w.searchPresented)
  w.searchPresented = true
  editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
  #expect(!w.searchPresented)
}
