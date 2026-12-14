import SwiftUI
import VaultKit

extension Workspace {
  func related(_ id: String, reverse: Bool = false) -> [Todo] {
    let ids = Set(
      dependencies.compactMap { edge -> String? in
        if reverse { return edge.requiresID == id ? edge.taskID : nil }
        return edge.taskID == id ? edge.requiresID : nil
      })
    return ids.isEmpty ? [] : tasks.filter { ids.contains($0.id) }
  }
  func link(_ task: Todo, _ other: Todo, add: Bool) {
    perform { v in
      try v.link(Dependency(task.id, other.id), add: add)
      dependencies = try v.dependencies()
      if add && !task.done && isBlocked(task.id) {
        var updated = tasks.first(where: { $0.id == task.id }) ?? task
        updated.lane = "queue"
        _ = try v.change(updated)
        if let index = tasks.firstIndex(where: { $0.id == task.id }) { tasks[index] = updated }
      }
    }
  }
  func impact(_ item: Removal) -> String {
    let ids: Set<String>
    switch item {
    case .task(let task): ids = [task.id]
    case .group(let group):
      ids = Set(tasks.filter { path($0.groupID).contains(where: { $0.id == group.id }) }.map(\.id))
    default: return ""
    }
    let affected = Set(dependencies.compactMap { ids.contains($0.requiresID) ? $0.taskID : nil })
      .subtracting(ids)
    let titles = tasks.filter { affected.contains($0.id) }.map(\.title)
    return titles.isEmpty
      ? ""
      : "\n" + t("Bağlantısı kaldırılacak görevler – ", "Links will be removed from – ")
        + titles.joined(separator: ", ")
  }
}
struct BlockerBadge: View {
  @Environment(Workspace.self) var w
  let task: Todo
  var body: some View {
    let blockers = w.related(task.id).filter { !$0.done }
    if !task.done && !blockers.isEmpty {
      if blockers.count == 1 {
        Button {
          w.selected = blockers[0].id
        } label: {
          badge(1)
        }.buttonStyle(.plain).help(blockers[0].title)
      } else {
        Menu {
          ForEach(blockers) { b in Button(b.title) { w.selected = b.id } }
        } label: {
          badge(blockers.count)
        }.menuStyle(.borderlessButton).fixedSize()
      }
    }
  }
  func badge(_ count: Int) -> some View {
    Label(w.t("\(count) iş bekliyor", "Waiting on \(count)"), systemImage: "link").font(
      .caption.weight(.medium)
    ).foregroundStyle(.orange).padding(5).background(
      .orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
  }
}
struct DependencySection: View {
  @Environment(Workspace.self) var w
  let task: Todo
  var body: some View {
    let required = w.related(task.id)
    let waiting = w.related(task.id, reverse: true)
    let root = w.path(task.groupID).first?.id
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(w.t("Bağımlılıklar", "Dependencies")).font(.headline)
        Spacer()
        Menu {
          let candidates = w.tasks.filter { other in
            other.id != task.id && root != nil && w.path(other.groupID).first?.id == root
              && !required.contains(where: { $0.id == other.id })
          }
          if candidates.isEmpty { Text(w.t("Başka görev yok", "No other tasks")) }
          ForEach(candidates) { other in
            Button((w.group(other.groupID)?.name ?? "") + " / " + other.title) {
              w.link(task, other, add: true)
            }
          }
        } label: {
          Image(systemName: "plus")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(
          w.t("Beklenen görev ekle", "Add prerequisite"))
      }
      ForEach(required) { other in row(other, reverse: false) }
      if !waiting.isEmpty {
        Text(w.t("Bu görevi bekleyenler", "Depends on this task")).font(.caption).foregroundStyle(
          .secondary)
        ForEach(waiting) { other in row(other, reverse: true) }
      }
    }
  }
  func row(_ other: Todo, reverse: Bool) -> some View {
    HStack {
      Button {
        w.selected = other.id
      } label: {
        Label(other.title, systemImage: other.done ? "checkmark.circle.fill" : "link").lineLimit(2)
      }.buttonStyle(.plain)
      Spacer()
      Button {
        w.link(reverse ? other : task, reverse ? task : other, add: false)
      } label: {
        Image(systemName: "minus.circle")
      }.buttonStyle(.plain).help(w.t("Bağlantıyı kaldır", "Unlink"))
    }
  }
}
