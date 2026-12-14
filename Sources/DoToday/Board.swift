import SwiftUI
import VaultKit

struct MainArea: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  @FocusState var searching: Bool
  var body: some View {
    @Bindable var w = w
    let project = w.project
    let overview = project != nil && w.projectTab == .overview
    let notes = project != nil && w.projectTab == .notes
    let library = project != nil && w.projectTab == .files
    let items = notes || library ? [] : w.visible
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        if let root = w.path(w.page.groupID).first, project == nil {
          Button {
            w.navigate(.group(root.id))
          } label: {
            Label(breadcrumb, systemImage: "chevron.left").lineLimit(1)
          }.buttonStyle(.plain).foregroundStyle(.secondary)
        } else {
          Text(breadcrumb).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        if let group = w.group(w.page.groupID) {
          Menu {
            if group.parent == nil {
              Button(w.t("Kategori ekle", "Add category")) {
                w.editor = .group(Grouping("", parent: group.id))
              }
            }
            Button(w.t("Düzenle", "Edit")) { w.editor = .group(group) }
            Button(w.t("Sil", "Delete"), role: .destructive) { w.removal = .group(group) }
          } label: {
            Image(systemName: "ellipsis")
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
      }
      HStack(spacing: 10) {
        if w.page == .search {
          TextField(w.name(.search), text: $w.search).textFieldStyle(.plain).font(.title2)
            .focused($searching)
            .onAppear { searching = true }
        } else {
          if let project {
            Image(systemName: project.icon).font(.title2).foregroundStyle(
              design.color(project.color)
            )
            .frame(width: 38, height: 38).background(
              design.color(project.color).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
          }
          Text(w.name(w.page)).font(.system(size: 29, weight: .bold)).lineLimit(1)
            .minimumScaleFactor(0.6)
          Spacer(minLength: 0)
          Button {
            w.openSearch()
          } label: {
            Image(systemName: "magnifyingglass").toolButton()
          }
          .buttonStyle(.plain).help(w.t("Ara", "Search"))
        }
        if !overview && !notes && !library {
          Menu {
            if w.page == .search {
              Toggle(
                w.t("Yalnızca projesiz görevler", "Only unassigned tasks"), isOn: $w.unassignedOnly)
            }
            FilterOptions()
            Toggle(w.t("Tamamlananları gizle", "Hide completed"), isOn: $w.hideDone)
            Picker(w.t("Öncelik", "Priority"), selection: $w.priorityFilter) {
              Text(w.t("Tümü", "All")).tag(-1)
              ForEach(0..<4) { i in Text(w.priorities[i]).tag(i) }
            }
          } label: {
            Image(
              systemName: w.hasFilters
                ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
            ).toolButton()
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(
            w.t("Filtrele", "Filter"))
        }
        Button {
          if overview, let project {
            w.editor = .group(Grouping("", parent: project.id))
          } else {
            w.newTask()
          }
        } label: {
          Label(
            overview ? w.t("Kategori ekle", "Add category") : w.t("Yeni görev", "New task"),
            systemImage: "plus"
          ).fontWeight(.medium)
            .padding(.horizontal, 12).frame(height: 32).foregroundStyle(design.ink)
            .background(
              design.fill, in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.14)))
        }.buttonStyle(.plain).fixedSize()
      }
      if let summary = w.group(w.page.groupID)?.summary, !summary.isEmpty {
        Text(summary).foregroundStyle(.secondary).lineLimit(2).padding(.top, -10)
      }
      if project != nil { ProjectTabs() }
      if let project, library {
        ProjectFiles(project: project).id(project.id)
      } else if let project, overview {
        ProjectOverview(project: project, items: items).id(project.id)
      } else if let project, notes {
        ProjectNotes(project: project).id(project.id)
      } else {
        if w.hasFilters || w.activeView != nil || (project != nil && !w.projectViews.isEmpty) {
          FilterBar()
        }
        if project == nil {
          HStack {
            HStack(spacing: 2) {
              ForEach(LayoutMode.allCases, id: \.self) { mode in
                Button {
                  w.mode = mode
                } label: {
                  Label(
                    w.modeName(mode),
                    systemImage: ["rectangle.split.3x1", "list.bullet", "calendar"][mode.rawValue]
                  )
                  .fontWeight(w.mode == mode ? .semibold : .regular)
                  .padding(.horizontal, 11).frame(height: 30)
                  .background(
                    w.mode == mode ? design.accent.opacity(0.17) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                  )
                  .contentShape(Rectangle())
                }.buttonStyle(.plain)
              }
            }.padding(3).surface(.clear, radius: 9)
            Spacer(minLength: 0)
            if w.mode == .board {
              Button {
                w.editor = .lane(Lane(""))
              } label: {
                Image(systemName: "plus.square.on.square").toolButton()
              }
              .buttonStyle(.plain).help(w.t("Sütun ekle", "Add column"))
            }
          }
        }
        switch w.mode {
        case .board: Board(items: items)
        case .list:
          ScrollView {
            LazyVStack(spacing: 7) {
              ForEach(items) { task in TaskTile(task: task, compact: true) }
            }.padding(1)
          }.overlay {
            if items.isEmpty {
              ContentUnavailableView(w.t("Görev yok", "No tasks"), systemImage: "checkmark.circle")
            }
          }
        case .calendar: MonthView(items: items)
        }
      }
    }.padding(.horizontal, 18).padding(.bottom, 20).padding(.top, 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
  var breadcrumb: String {
    let path = w.path(w.page.groupID)
    return path.isEmpty
      ? "DoToday   /   " + w.name(w.page)
      : ([w.t("Projeler", "Projects")] + path.dropLast().map(\.name)).joined(separator: "   /   ")
  }
}

struct Board: View {
  @Environment(Workspace.self) var w
  let items: [Todo]
  var body: some View {
    GeometryReader { proxy in
      let width = max(218, (proxy.size.width - 24) / 3)
      let grouped = Dictionary(grouping: items, by: \.lane)
      ScrollView(.horizontal) {
        HStack(spacing: 12) {
          ForEach(w.lanes) { lane in
            ColumnView(lane: lane, items: grouped[lane.id] ?? [])
              .frame(width: width, height: max(100, proxy.size.height - 12))
          }
        }
      }
    }
  }
}
struct ColumnView: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let lane: Lane
  let items: [Todo]
  @State var targeted = false
  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Circle().fill(design.color(lane.color)).frame(width: 9, height: 9)
        Text(w.label(lane)).font(.headline).lineLimit(1)
        Text(String(items.count)).monospacedDigit().font(.caption.weight(.medium)).foregroundStyle(
          .secondary
        ).padding(.horizontal, 6).frame(height: 18).background(
          .primary.opacity(0.06), in: Capsule())
        Spacer()
        Menu {
          Button(w.t("Sütunu düzenle", "Edit column")) { w.editor = .lane(lane) }
          Button(w.t("Sütun ekle", "Add column")) { w.editor = .lane(Lane("")) }
          if !["queue", "doing", "done"].contains(lane.id) {
            Button(w.t("Sütunu sil", "Delete column"), role: .destructive) {
              w.removal = .lane(lane)
            }
          }
        } label: {
          Image(systemName: "ellipsis").frame(width: 24, height: 22)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      }.padding(.horizontal, 8).padding(.top, 5)
      ScrollView {
        LazyVStack(spacing: design.compact ? 6 : 10) {
          ForEach(items) { task in TaskTile(task: task, compact: false) }
        }.padding(1)
      }
      Button {
        w.newTask(lane: lane.id)
      } label: {
        Label(w.t("Görev ekle", "Add task"), systemImage: "plus").frame(
          maxWidth: .infinity, alignment: .leading
        )
        .padding(.horizontal, 12).frame(height: 32).foregroundStyle(.secondary).surface(
          .clear, radius: 8)
      }.buttonStyle(.plain).modifier(NavigationHover()).padding(3)
    }
    .padding(6).surface(
      design.color(lane.color).opacity(design.dark ? 0.055 : 0.034),
      border: targeted ? design.accent : .primary.opacity(0.055), radius: 12
    )
    .dropDestination(for: String.self) { ids, _ in
      guard let id = ids.first else { return false }
      return w.drop(id, lane: lane.id)
    } isTargeted: {
      targeted = $0
    }
  }
}
struct TaskTile: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let task: Todo
  let compact: Bool
  @State var target = false
  @State private var hovering = false
  var body: some View {
    let active = task.id == w.selected || target
    VStack(alignment: .leading, spacing: design.compact ? 5 : 10) {
      HStack(alignment: .firstTextBaseline, spacing: 9) {
        Check(task: task)
        Text(task.title).font(.system(size: 14, weight: .semibold)).strikethrough(task.done)
          .lineLimit(2)
        Spacer(minLength: 0)
        if w.importing[task.id] != nil { ProgressView().controlSize(.small) }
        if compact, let lane = w.lanes.first(where: { $0.id == task.lane }) {
          Text(w.label(lane)).foregroundStyle(design.color(lane.color))
        }
      }
      if !compact && !task.detail.isEmpty {
        Text(task.detail).lineLimit(design.compact ? 1 : 2).foregroundStyle(.secondary)
      }
      if task.priority > 0 || task.groupID != nil || !task.tags.isEmpty || (compact && hasMetadata)
      {
        HStack(spacing: 6) {
          if task.priority > 0 {
            badge(
              w.priorities[task.priority], ["", "arrow.down", "equal", "arrow.up"][task.priority],
              design.color([1, 2, 4, 7][task.priority]))
          }
          if let project = w.project == nil ? w.path(task.groupID).first : w.group(task.groupID) {
            badge(project.name, project.icon, design.color(project.color))
          }
          if !task.tags.isEmpty { Text(task.tags).foregroundStyle(.secondary).lineLimit(1) }
          if compact {
            Spacer()
            metadata
          }
        }.font(.caption)
      }
      if !compact && hasMetadata { metadata }
      BlockerBadge(task: task)
    }
    .padding(design.compact ? (compact ? 6 : 9) : (compact ? 10 : 14))
    .frame(maxWidth: .infinity, alignment: .leading)
    .surface(
      active ? design.selected : design.card,
      border: active
        ? design.accent : hovering ? design.accent.opacity(0.5) : .primary.opacity(0.10)
    )
    .onHover { hovering = $0 }
    .contentShape(Rectangle()).onTapGesture { w.selected = task.id }
    .contextMenu { TaskMenu(task: task) }
    .draggable(task.id)
    .dropDestination(for: CardDrop.self) { items, _ in
      w.receive(items, on: task, compact: compact)
    } isTargeted: {
      target = $0
    }
  }
  var hasMetadata: Bool {
    (!task.done && task.reminder != nil) || !task.steps.isEmpty || task.due != nil
      || task.frequency != .none
      || w.files.contains { $0.todoID == task.id }
  }
  @ViewBuilder var metadata: some View {
    HStack(spacing: 13) {
      if !task.steps.isEmpty {
        Label("\(task.steps.filter(\.done).count) / \(task.steps.count)", systemImage: "checklist")
      }
      if let due = task.due {
        Label(
          due.formatted(.dateTime.day().month(.abbreviated).locale(w.locale)),
          systemImage: "calendar"
        ).foregroundStyle(
          !task.done && due < w.calendar.startOfDay(for: w.now) ? design.color(7) : Color.secondary)
      }
      if !task.done && task.reminder != nil { Image(systemName: "bell") }
      if task.frequency != .none { Image(systemName: "repeat") }
      let count = w.files.lazy.filter { $0.todoID == task.id }.count
      if count > 0 { Label(String(count), systemImage: "paperclip") }
    }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
  }
  func badge(_ name: String, _ icon: String, _ color: Color) -> some View {
    Label(name, systemImage: icon).lineLimit(1).foregroundStyle(color).padding(.horizontal, 7)
      .padding(.vertical, 4).background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
  }
}
struct Check: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let task: Todo
  var body: some View {
    Button {
      w.toggle(task)
    } label: {
      Image(systemName: task.done ? "checkmark.square.fill" : "square")
        .font(.system(size: 16)).foregroundStyle(task.done ? design.accent : Color.secondary)
    }.buttonStyle(.plain).help(w.t("Tamamlanma durumunu değiştir", "Toggle completion"))
  }
}
struct TaskMenu: View {
  @Environment(Workspace.self) var w
  let task: Todo
  var body: some View {
    Button(w.t("Ayrıntılar", "Details")) { w.selected = task.id }
    Menu(w.t("Durum", "Status")) {
      ForEach(w.lanes) { lane in
        Button(w.label(lane)) { w.binding(task, \.lane).wrappedValue = lane.id }
      }
    }
    Button(w.t("Şablon olarak kaydet…", "Save as template…")) {
      w.templateEditor = TaskTemplate(task)
    }
    Button(w.t("Görevi sil", "Delete task"), role: .destructive) { w.removal = .task(task) }
  }
}
