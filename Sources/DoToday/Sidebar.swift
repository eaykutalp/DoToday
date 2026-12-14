import SwiftUI
import VaultKit

struct Sidebar: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let folder: URL
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("DoToday").font(.headline).padding(.leading, 78).frame(height: 22)
      HStack(spacing: 10) {
        Text(String(folder.lastPathComponent.prefix(1)).uppercased()).font(.headline)
          .frame(width: 30, height: 30).background(
            design.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
        Menu(folder.lastPathComponent) {
          VaultButtons()
          Button(w.t("Finder’da göster", "Show in Finder")) { NSWorkspace.shared.open(folder) }
          Button(w.t("Kasayı kapat", "Close vault")) { w.closeVault() }
          Divider()
          SettingsLink { Text(w.t("Görünüm ve dil", "Appearance and language")) }
        }.menuStyle(.borderlessButton).fontWeight(.semibold).lineLimit(1).tint(.primary)
      }.padding(5)
      Button {
        w.openSearch()
      } label: {
        HStack {
          Image(systemName: "magnifyingglass")
          Text(w.t("Ara", "Search"))
          Spacer()
          Text("⌘K").font(.caption.weight(.medium)).padding(.horizontal, 5).padding(.vertical, 2)
            .surface(.primary.opacity(0.025), radius: 5)
        }.padding(10).foregroundStyle(.secondary).surface(
          w.page == .search ? design.accent.opacity(0.14) : Color.clear)
      }.buttonStyle(.plain).modifier(NavigationHover())
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          HStack {
            Text(w.t("PROJELER", "PROJECTS")).font(.caption.weight(.semibold)).foregroundStyle(
              .secondary)
            Spacer()
            Button {
              w.editor = .group(Grouping(""))
            } label: {
              Image(systemName: "plus").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain).help(w.t("Yeni proje", "New project"))
          }.padding(.horizontal, 9).padding(.top, 4).padding(.bottom, 4)
          ForEach(w.groups.filter { $0.parent == nil }.sorted { $0.position < $1.position }) {
            group in
            let categories = w.groups.filter { $0.parent == group.id }.sorted {
              $0.position < $1.position
            }
            GroupRow(group: group, hasCategories: !categories.isEmpty)
            if !w.collapsed.contains(group.id) {
              ForEach(categories) { category in GroupRow(group: category, hasCategories: false) }
            }
          }
        }
      }
      Divider()
      AppearanceLink().buttonStyle(.plain).padding(.horizontal, 6).padding(.bottom, 3)
    }
    .padding(.horizontal, 11).padding(.vertical, 10)
    .background(design.sidebar).ignoresSafeArea(.container, edges: .top)
  }
}

struct GroupRow: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let group: Grouping
  let hasCategories: Bool
  @State private var over = false
  @State private var dragEdge: DropEdge?
  enum DropEdge: Equatable { case before, after }
  var body: some View {
    let closed = w.collapsed.contains(group.id)
    let page = Page.group(group.id)
    HStack(spacing: 5) {
      if hasCategories {
        Button {
          if closed { w.collapsed.remove(group.id) } else { w.collapsed.insert(group.id) }
        } label: {
          Image(systemName: closed ? "chevron.right" : "chevron.down").font(
            .system(size: 9, weight: .semibold)
          ).frame(width: 14, height: 28)
        }.buttonStyle(.plain)
      } else {
        Color.clear.frame(width: 14, height: 1)
      }
      Button {
        w.navigate(page)
      } label: {
        HStack(spacing: 9) {
          Image(systemName: group.icon).foregroundStyle(design.color(group.color)).frame(width: 17)
          Text(group.name).lineLimit(1).fontWeight(group.parent == nil ? .semibold : .regular)
          Spacer(minLength: 0)
        }.frame(height: design.compact ? 28 : 34).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
    .padding(.leading, group.parent == nil ? 0 : 16)
    .background(
      w.page == page || over ? design.accent.opacity(0.17) : Color.clear,
      in: RoundedRectangle(cornerRadius: 7)
    )
    .modifier(NavigationHover())
    .contextMenu {
      if group.parent == nil {
        Button(w.t("Kategori ekle", "Add category")) {
          w.editor = .group(Grouping("", parent: group.id))
        }
      }
      Button(w.t("Düzenle", "Edit")) { w.editor = .group(group) }
      Button(w.t("Sil", "Delete"), role: .destructive) { w.removal = .group(group) }
    }
    .draggable(group.id)
    .overlay(alignment: .top) {
      if dragEdge == .before {
        Capsule().fill(design.accent).frame(height: 3).padding(.horizontal, 5).offset(y: -2)
      }
    }
    .overlay(alignment: .bottom) {
      if dragEdge == .after {
        Capsule().fill(design.accent).frame(height: 3).padding(.horizontal, 5).offset(y: 2)
      }
    }
    .dropDestination(for: String.self) { values, _ in
      guard let id = values.first else { return false }
      if let dragged = w.group(id) {
        guard dragged.parent == group.parent, dragged.id != group.id else { return false }
        let siblings = w.groups.filter { $0.parent == group.parent }.sorted {
          $0.position < $1.position
        }
        let target = w.insertionTarget(in: siblings, id: group.id, after: dragEdge == .after)
        if group.parent == nil {
          w.reorderProjects(siblings, id: id, before: target)
        } else {
          w.reorderGroups(siblings, id: id, before: target)
        }
        return true
      }
      if let task = w.tasks.first(where: { $0.id == id }) {
        guard group.parent != nil, task.groupID != group.id else { return false }
        var moved = task
        moved.groupID = group.id
        w.update(moved)
        return true
      }
      return false
    } isTargeted: {
      over = $0
      if !$0 { dragEdge = nil }
    }
    .onContinuousHover { phase in
      guard case .active(let location) = phase, over else { return }
      dragEdge = location.y < (design.compact ? 14 : 17) ? .before : .after
    }
  }
}

struct EditorSheet: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let value: Editor
  @State var name = ""
  @State var summary = ""
  @State var color = 0
  @State var icon = "folder"
  @FocusState var focused: Bool
  let icons = [
    "folder", "briefcase", "house", "hammer", "chevron.left.forwardslash.chevron.right", "pencil",
    "megaphone", "book", "heart", "star", "airplane", "flag", "number", "bolt", "person.2",
    "music.note",
  ]
  var title: String {
    switch value {
    case .group(let g):
      if g.parent == nil {
        w.t("Proje", "Project")
      } else {
        w.t("Kategori", "Category")
      }
    case .task: w.t("Yeni görev", "New task")
    case .lane: w.t("Sütun", "Column")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(title).font(.title2.bold())
      if case .task = value {
        Text(
          w.groups.isEmpty
            ? w.t("Önce bir proje ve kategori oluştur.", "Create a project and a category first.")
            : w.t(
              "Görev eklemek için önce bir kategori oluştur.",
              "Create a category before adding a task.")
        ).foregroundStyle(.secondary)
        HStack {
          Spacer()
          Button(w.t("Vazgeç", "Cancel")) { w.editor = nil }.keyboardShortcut(.cancelAction)
          if let parent = w.project ?? w.groups.first(where: { $0.parent == nil }) {
            Button(w.t("Kategori oluştur", "Create category")) {
              w.editor = .group(Grouping("", parent: parent.id))
            }.keyboardShortcut(.defaultAction)
          } else {
            Button(w.t("Proje oluştur", "Create project")) { w.editor = .group(Grouping("")) }
              .keyboardShortcut(.defaultAction)
          }
        }
      } else {
        TextField(w.t("Ad", "Name"), text: $name).focused($focused).controlSize(.large).onSubmit {
          commit()
        }
        if case .lane = value {
        } else {
          TextField(w.t("Açıklama", "Description"), text: $summary, axis: .vertical).lineLimit(
            2...5)
        }
        if case .group = value {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8)) {
            ForEach(icons, id: \.self) { symbol in
              Button {
                icon = symbol
              } label: {
                Image(systemName: symbol).frame(width: 32, height: 30).foregroundStyle(
                  design.color(color)
                )
                .surface(icon == symbol ? design.accent.opacity(0.2) : Color.clear, radius: 6)
              }.buttonStyle(.plain)
            }
          }
        }
        ItemColorPicker(value: $color)
        HStack {
          Spacer()
          Button(w.t("Vazgeç", "Cancel")) { w.editor = nil }.keyboardShortcut(.cancelAction)
          Button(w.t("Kaydet", "Save")) { commit() }.tint(design.control).keyboardShortcut(
            .defaultAction
          ).disabled(
            !canSave)
        }
      }
    }.padding(24).frame(width: 420).onAppear {
      switch value {
      case .group(let g):
        name = g.name
        color = w.group(g.id) == nil ? Theme.follow : g.color
        icon = g.icon
        summary = g.summary
      case .lane(let l):
        name = w.label(l)
        color = w.lanes.contains(where: { $0.id == l.id }) ? l.color : Theme.follow
      case .task: break
      }
      focused = true
    }
  }
  var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  var canSave: Bool { !clean.isEmpty }
  func commit() {
    guard canSave else { return }
    switch value {
    case .group(var g):
      g.name = clean
      g.summary = summary
      g.icon = icon
      g.color = color
      w.save(.group(g))
    case .lane(var l):
      l.name = clean
      l.color = color
      w.save(.lane(l))
    case .task: break
    }
  }
}

struct CategoryPicker: View {
  @Environment(Workspace.self) var w
  @Binding var selection: String?
  let categories: [Grouping]
  var body: some View {
    Picker(w.t("Kategori", "Category"), selection: $selection) {
      if !categories.contains(where: { $0.id == selection }) {
        Text(w.t("Kategori seç", "Choose category")).tag(selection).disabled(true)
      }
      ForEach(categories) { category in
        Text(w.path(category.id).map(\.name).joined(separator: " / ")).tag(Optional(category.id))
      }
    }
  }
}
