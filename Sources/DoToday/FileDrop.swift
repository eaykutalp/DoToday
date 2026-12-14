import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// A single destination on the card handles both Finder files and internal task drags.
enum CardDrop: Transferable {
  case file(URL)
  case task(String)

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(importedContentType: .fileURL) { data in
      guard let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else {
        throw CocoaError(.fileReadUnsupportedScheme)
      }
      return CardDrop.file(url)
    }
    ProxyRepresentation(importing: { (id: String) in CardDrop.task(id) })
  }
}

extension Workspace {
  @discardableResult
  func importFiles(_ urls: [URL], owner: String, project: Bool = false) -> Task<Void, Never>? {
    guard let vault, !urls.isEmpty, urls.allSatisfy(\.isFileURL),
      project ? group(owner) != nil : tasks.contains(where: { $0.id == owner })
    else { return nil }
    importing[owner, default: 0] += 1
    return Task {
      defer {
        if self.vault === vault {
          importing[owner, default: 1] -= 1
          if importing[owner] == 0 { importing.removeValue(forKey: owner) }
        }
      }
      do {
        try await Task.detached(priority: .userInitiated) {
          try vault.attach(urls, to: owner, project: project)
        }.value
        if self.vault === vault { files = try vault.attachments() }
      } catch {
        if self.vault === vault { self.error = error.localizedDescription }
      }
    }
  }

  func receive(_ items: [CardDrop], on task: Todo, compact: Bool) -> Bool {
    let urls = items.compactMap {
      if case .file(let url) = $0 { return url }
      return nil
    }
    if !urls.isEmpty { return importFiles(urls, owner: task.id) != nil }
    if case .task(let id) = items.first {
      return drop(id, lane: compact ? nil : task.lane, target: task.id)
    }
    return false
  }
}

struct FileTarget: ViewModifier {
  @Environment(Workspace.self) var w
  @Environment(\.design) var design
  let owner: String
  @State private var targeted = false
  func body(content: Content) -> some View {
    content.contentShape(Rectangle())
      .overlay {
        if targeted {
          RoundedRectangle(cornerRadius: 10).fill(design.accent.opacity(0.1))
            .overlay(
              RoundedRectangle(cornerRadius: 10).strokeBorder(
                design.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
            .allowsHitTesting(false)
        }
      }
      .dropDestination(for: URL.self) { urls, _ in
        w.importFiles(urls, owner: owner) != nil
      } isTargeted: {
        targeted = $0
      }
  }
}
