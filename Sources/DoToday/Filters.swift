import SwiftUI
import VaultKit

extension Workspace {
  var hasFilters: Bool {
    unassignedOnly || priorityFilter != -1 || hideDone || !tagFilter.isEmpty || dueFilter != .any
  }
  func clearFilters() {
    unassignedOnly = false
    priorityFilter = -1
    hideDone = false
    tagFilter = ""
    dueFilter = .any
    activeView = nil
  }
  func tags(of task: Todo) -> [String] {
    task.tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }
  var projectViews: [SavedView] { views.filter { $0.projectID == project?.id } }
  func makeView() -> SavedView? {
    guard let project else { return nil }
    var view = SavedView(projectID: project.id)
    view.due = dueFilter
    view.tag = tagFilter
    view.priority = priorityFilter
    view.hideDone = hideDone
    view.layout = mode.rawValue
    return view
  }
  func apply(_ view: SavedView) {
    guard view.projectID == project?.id else { return }
    showMode(LayoutMode(rawValue: view.layout) ?? .list)
    tagFilter = view.tag
    dueFilter = view.due
    hideDone = view.hideDone
    priorityFilter = view.priority
    activeView = view.id
    month = now
  }
  func dueName(_ option: DueFilter) -> String {
    switch option {
    case .any: t("Tümü", "All")
    case .today: t("Bugün", "Today")
    case .overdue: t("Gecikmiş", "Overdue")
    case .week: t("Bu hafta", "This week")
    case .missing: t("Tarihsiz", "No date")
    }
  }
}
struct FilterOptions: View {
  @Environment(Workspace.self) var w
  var body: some View {
    @Bindable var w = w
    Picker(w.t("Son tarih", "Due date"), selection: $w.dueFilter) {
      ForEach(DueFilter.allCases, id: \.self) { d in Text(w.dueName(d)).tag(d) }
    }
    Picker(w.t("Etiket", "Tag"), selection: $w.tagFilter) {
      Text(w.t("Tümü", "All")).tag("")
      ForEach(Set(w.tasks.flatMap { w.tags(of: $0) }).sorted(), id: \.self) { tag in
        Text(tag).tag(tag)
      }
    }
    if w.project != nil {
      Button(w.t("Görünümü kaydet…", "Save view…")) { w.viewEditor = w.makeView() }
      if let old = w.projectViews.first(where: { $0.id == w.activeView }) {
        Button(w.t("Görünümü güncelle…", "Update view…")) {
          var draft = w.makeView()
          draft?.id = old.id
          draft?.name = old.name
          w.viewEditor = draft
        }
      }
    }
    Button(w.t("Filtreleri temizle", "Clear filters")) { w.clearFilters() }
    Divider()
  }
}
struct FilterBar: View {
  @Environment(Workspace.self) var w
  @Environment(\.design) var design
  var body: some View {
    HStack {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          ForEach(w.projectViews) { v in
            Button {
              w.apply(v)
            } label: {
              Label(v.name, systemImage: "bookmark").padding(.horizontal, 9).frame(height: 26)
                .surface(w.activeView == v.id ? design.selected : design.card, radius: 7)
            }.buttonStyle(.plain).contextMenu {
              Button(w.t("Düzenle", "Edit")) { w.viewEditor = v }
              Button(w.t("Sil", "Delete"), role: .destructive) { w.removal = .view(v) }
            }
          }
          if w.hasFilters { Text(w.filterSummary).foregroundStyle(.secondary).lineLimit(1) }
        }
      }.frame(height: 28)
      if w.hasFilters || w.activeView != nil {
        Button {
          w.clearFilters()
        } label: {
          Image(systemName: "xmark.circle.fill")
        }.buttonStyle(.plain).help(w.t("Temizle", "Clear"))
      }
    }.font(.callout)
  }
}
extension Workspace {
  var filterSummary: String {
    var labels = [String]()
    if hideDone { labels.append(t("Açık", "Open")) }
    if priorityFilter >= 0 { labels.append(priorities[priorityFilter]) }
    if !tagFilter.isEmpty { labels.append("#" + tagFilter) }
    if dueFilter != .any { labels.append(dueName(dueFilter)) }
    if unassignedOnly { labels.append(t("Projesiz", "Unassigned")) }
    return labels.joined(separator: " · ")
  }
}
struct ViewEditor: View {
  @Environment(Workspace.self) var w
  @State var draft: SavedView
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(w.t("Proje görünümü", "Project view")).font(.title2.bold())
      TextField(w.t("Görünüm adı", "View name"), text: $draft.name)
      Picker(w.t("Düzen", "Layout"), selection: $draft.layout) {
        ForEach(LayoutMode.allCases, id: \.self) { mode in Text(w.modeName(mode)).tag(mode.rawValue)
        }
      }
      Picker(w.t("Öncelik", "Priority"), selection: $draft.priority) {
        Text(w.t("Tümü", "All")).tag(-1)
        ForEach(0..<4) { i in Text(w.priorities[i]).tag(i) }
      }
      Picker(w.t("Son tarih", "Due date"), selection: $draft.due) {
        ForEach(DueFilter.allCases, id: \.self) { d in Text(w.dueName(d)).tag(d) }
      }
      TextField(w.t("Etiket", "Tag"), text: $draft.tag)
      Toggle(w.t("Tamamlananları gizle", "Hide completed"), isOn: $draft.hideDone)
      HStack {
        Spacer()
        Button(w.t("Vazgeç", "Cancel")) { w.viewEditor = nil }.keyboardShortcut(.cancelAction)
        Button(w.t("Kaydet", "Save")) {
          draft.tag = draft.tag.trimmingCharacters(in: .whitespacesAndNewlines)
          w.perform { v in
            try v.save(draft)
            w.views = try v.all(SavedView.self)
            w.apply(draft)
          }
          w.viewEditor = nil
        }.keyboardShortcut(.defaultAction).disabled(
          draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.padding(22).frame(width: 370)
  }
}
