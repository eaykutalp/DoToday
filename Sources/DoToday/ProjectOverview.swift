import SwiftUI
import VaultKit

struct ProjectTabs: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  var body: some View {
    ViewThatFits(in: .horizontal) {
      bar(compact: false).fixedSize(horizontal: true, vertical: false)
      bar(compact: true)
    }.frame(maxWidth: .infinity, alignment: .leading).background(alignment: .bottom) { Divider() }
  }
  func bar(compact: Bool) -> some View {
    HStack(spacing: compact ? 6 : 20) {
      ForEach(ProjectTab.allCases, id: \.self) { tab in
        let active = w.projectTab == tab
        Button {
          w.selectTab(tab)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: icon(tab))
            if !compact { Text(title(tab)) }
          }.fontWeight(active ? .semibold : .regular)
            .foregroundStyle(active ? design.accent : Color.secondary)
            .padding(.horizontal, compact ? 9 : 3).frame(height: 36)
            .overlay(alignment: .bottom) {
              if active { Capsule().fill(design.accent).frame(height: 2) }
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(title(tab))
      }
      if w.projectTab == .tasks {
        Divider().frame(height: 16)
        ForEach([LayoutMode.list, .board], id: \.self) { mode in
          Button {
            w.mode = mode
          } label: {
            Image(systemName: mode == .board ? "rectangle.split.3x1" : "list.bullet")
              .foregroundStyle(w.mode == mode ? design.accent : Color.secondary)
              .frame(width: 24, height: 26).contentShape(Rectangle())
          }.buttonStyle(.plain).help(w.modeName(mode))
        }
      }
    }
  }
  func title(_ tab: ProjectTab) -> String {
    switch tab {
    case .overview: w.t("Genel Bakış", "Overview")
    case .tasks: w.t("Tüm Görevler", "All Tasks")
    case .calendar: w.t("Takvim", "Calendar")
    case .files: w.t("Dosyalar", "Files")
    case .notes: w.t("Notlar", "Notes")
    }
  }
  func icon(_ tab: ProjectTab) -> String {
    switch tab {
    case .overview: "square.grid.2x2"
    case .tasks: "checklist"
    case .calendar: "calendar"
    case .files: "folder"
    case .notes: "note.text"
    }
  }
}

struct TaskCounts {
  var total = 0
  var finished = 0
  var doing = 0
  var fraction: Double { total == 0 ? 0 : Double(finished) / Double(total) }
  mutating func include(_ item: Todo) {
    total += 1
    if item.done { finished += 1 }
    if item.lane == "doing" { doing += 1 }
  }
}

struct ProjectStats {
  let categories: [Grouping]
  var total = TaskCounts()
  var counts: [String: TaskCounts] = [:]
  var deadlines: [Todo] = []

  init(root: String, groups: [Grouping], items: [Todo]) {
    categories = groups.filter { $0.parent == root }
    let categoryIDs = Set(categories.map(\.id))
    for item in items {
      guard let id = item.groupID, id == root || categoryIDs.contains(id) else { continue }
      total.include(item)
      if id != root { counts[id, default: TaskCounts()].include(item) }
      if item.due != nil && !item.done { deadlines.append(item) }
    }
    deadlines.sort { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
  }
}

struct ProjectOverview: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let project: Grouping
  let items: [Todo]
  @AppStorage("headingList") private var list = false
  var body: some View {
    let stats = ProjectStats(root: project.id, groups: w.groups, items: items)
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        progress(stats.total)
        HStack {
          Text(w.t("Kategoriler", "Categories")).font(.title3.bold())
          Text(String(stats.categories.count)).foregroundStyle(.secondary)
          Spacer()
          Picker(w.t("Görünüm", "View"), selection: $list) {
            Image(systemName: "square.grid.2x2").tag(false)
            Image(systemName: "list.bullet").tag(true)
          }.pickerStyle(.segmented).tint(design.control).labelsHidden().frame(width: 76)
        }
        let columns =
          list
          ? [GridItem(.flexible())]
          : [GridItem(.adaptive(minimum: 245), spacing: 14, alignment: .top)]
        LazyVGrid(columns: columns, spacing: 12) {
          ForEach(stats.categories) { category in
            CategoryCard(
              category: category, counts: stats.counts[category.id] ?? TaskCounts(), list: list)
          }
          Button {
            w.editor = .group(Grouping("", parent: project.id))
          } label: {
            Label(w.t("Yeni kategori", "New category"), systemImage: "plus")
              .foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: list ? 52 : 142)
              .contentShape(Rectangle())
              .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(
                  .secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
              }
          }.buttonStyle(.plain)
        }
        HStack {
          Text(w.t("Yaklaşan teslimler", "Upcoming deadlines")).font(.title3.bold())
          Spacer()
          Button(w.t("Takvimi aç", "Open calendar")) { w.selectTab(.calendar) }.buttonStyle(.link)
        }.padding(.top, 8)
        if stats.deadlines.isEmpty {
          Text(w.t("Son tarihi olan açık görev yok.", "No open tasks with a due date."))
            .foregroundStyle(.secondary)
        } else {
          VStack(spacing: 0) {
            ForEach(stats.deadlines.prefix(6)) { task in
              if task.id != stats.deadlines.first?.id { Divider() }
              deadline(task)
            }
          }.surface(design.card)
        }
      }.padding(.horizontal, 2).padding(.bottom, 12)
    }
  }

  func progress(_ counts: TaskCounts) -> some View {
    VStack(spacing: 11) {
      HStack(spacing: 14) {
        metric(counts.total, w.t("Görev", "Tasks"))
        metric(
          counts.doing,
          w.lanes.first(where: { $0.id == "doing" }).map(w.label) ?? w.t("Yapılıyor", "In progress")
        )
        metric(
          counts.finished,
          w.lanes.first(where: { $0.id == "done" }).map(w.label) ?? w.t("Tamamlandı", "Done"))
        Spacer(minLength: 0)
        Text(counts.fraction, format: .percent.precision(.fractionLength(0))).font(.title2.bold())
          .foregroundStyle(design.color(project.color))
      }
      ProgressView(value: counts.fraction).tint(design.color(project.color))
    }.padding(.vertical, 8)
  }
  func metric(_ count: Int, _ name: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(String(count)).font(.title2.weight(.semibold)).monospacedDigit()
      Text(name).font(.callout).foregroundStyle(.secondary).lineLimit(1)
    }.frame(minWidth: 64, alignment: .leading)
  }
  func deadline(_ task: Todo) -> some View {
    HStack(spacing: 10) {
      Check(task: task)
      Text(task.title).lineLimit(1)
      Spacer()
      if let group = w.group(task.groupID), group.id != project.id {
        Label(group.name, systemImage: group.icon).font(.caption).foregroundStyle(
          design.color(group.color)
        ).lineLimit(1)
      }
      if let date = task.due {
        Text(dateTitle(date)).foregroundStyle(
          date < w.calendar.startOfDay(for: w.now) ? Color.red : Color.secondary
        )
        .frame(minWidth: 74, alignment: .trailing)
      }
    }.padding(.horizontal, 14).frame(height: 42)
      .background(task.id == w.selected ? design.accent.opacity(0.11) : .clear)
      .contentShape(Rectangle()).onTapGesture { w.selected = task.id }.contextMenu {
        TaskMenu(task: task)
      }.modifier(FileTarget(owner: task.id))
  }
  func dateTitle(_ date: Date) -> String {
    if w.calendar.isDateInToday(date) { return w.t("Bugün", "Today") }
    if w.calendar.isDateInTomorrow(date) { return w.t("Yarın", "Tomorrow") }
    return date.formatted(.dateTime.day().month(.abbreviated).locale(w.locale))
  }
}

private struct CategoryCard: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let category: Grouping
  let counts: TaskCounts
  let list: Bool
  @State var hover = false
  @State var target = false
  @State var dropAfter = false
  var color: Color { design.color(category.color) }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 10) {
        Image(systemName: category.icon).font(.system(size: 15, weight: .medium)).foregroundStyle(
          color
        )
        .frame(width: 32, height: 32).background(
          color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
        Text(category.name).font(.headline).lineLimit(1)
        Spacer(minLength: 0)
        if list {
          tally
          percentage
        }
        Menu {
          actions
        } label: {
          Image(systemName: "ellipsis").frame(width: 24, height: 22)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      }
      if !list {
        Text(category.summary).lineLimit(1).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        HStack {
          tally
          Spacer()
          percentage
        }
        ProgressView(value: counts.fraction).tint(color).controlSize(.small)
      }
    }.padding(.horizontal, 15).padding(.vertical, list ? 10 : 14)
      .frame(height: list ? 52 : 142)
      .surface(
        design.card,
        border: target || hover ? color.opacity(0.75) : .primary.opacity(0.11), radius: 12
      )
      .contentShape(Rectangle()).onHover { hover = $0 }
      .onTapGesture {
        if let parent = category.parent { w.collapsed.remove(parent) }
        w.navigate(.group(category.id))
      }.contextMenu { actions }
      .draggable(category.id)
      .overlay(alignment: .top) {
        if target && !dropAfter {
          Capsule().fill(design.accent).frame(height: 3).padding(.horizontal, 8).offset(y: -1)
        }
      }
      .overlay(alignment: .bottom) {
        if target && dropAfter {
          Capsule().fill(design.accent).frame(height: 3).padding(.horizontal, 8).offset(y: 1)
        }
      }
      .dropDestination(for: String.self) { ids, _ in
        guard let id = ids.first else { return false }
        if let other = w.group(id), other.parent == category.parent, other.id != category.id {
          let siblings = w.groups.filter { $0.parent == category.parent }.sorted {
            $0.position < $1.position
          }
          w.reorderGroups(
            siblings, id: id,
            before: w.insertionTarget(in: siblings, id: category.id, after: dropAfter))
          return true
        }
        if w.group(id) != nil { return false }
        if var task = w.tasks.first(where: { $0.id == id }), task.groupID != category.id {
          let old = task.groupID
          task.groupID = category.id
          w.update(task)
          return old != task.groupID
        }
        return false
      } isTargeted: {
        target = $0
      }
      .onContinuousHover { phase in
        guard case .active(let location) = phase, target else { return }
        dropAfter = location.y > (list ? 26 : 71)
      }
  }
  var tally: some View {
    Text(
      w.t(
        "\(counts.total) görev  ·  \(counts.total-counts.finished) açık",
        "\(counts.total) tasks  ·  \(counts.total-counts.finished) open")
    ).foregroundStyle(.secondary).font(.callout).lineLimit(1)
  }
  var percentage: some View {
    Text(counts.fraction, format: .percent.precision(.fractionLength(0))).font(
      .callout.weight(.semibold)
    ).foregroundStyle(color)
  }
  @ViewBuilder var actions: some View {
    Button(w.t("Düzenle", "Edit")) { w.editor = .group(category) }
    Button(w.t("Sil", "Delete"), role: .destructive) { w.removal = .group(category) }
  }
}
