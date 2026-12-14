import SwiftUI
import VaultKit

enum Page: Hashable {
  case start
  case group(String)
  case search
  var groupID: String? { if case .group(let id) = self { id } else { nil } }
}
enum ProjectTab: CaseIterable { case overview, tasks, calendar, notes, files }
enum LayoutMode: Int, CaseIterable { case board, list, calendar }
enum Editor: Identifiable {
  case group(Grouping)
  case lane(Lane)
  case task(Todo)
  var id: String {
    switch self {
    case .group(let g): g.id
    case .lane(let l): l.id
    case .task(let t): t.id
    }
  }
}
enum Removal {
  case group(Grouping)
  case task(Todo)
  case lane(Lane)
  case file(Attachment)
  case view(SavedView)
}

@MainActor @Observable final class Workspace {
  private let defaults: UserDefaults
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    self.appearance = Appearance.load(defaults)
    self.language = defaults.string(forKey: "language") ?? "tr"
    self.theme = defaults.integer(forKey: "theme")
  }
  var appearance: Appearance {
    didSet { appearance.save(defaults) }
  }
  var preferredScheme: ColorScheme? { theme == 0 ? nil : theme == 1 ? .light : .dark }
  var language: String {
    didSet { defaults.set(language, forKey: "language") }
  }
  var theme: Int {
    didSet { defaults.set(theme, forKey: "theme") }
  }
  var locale: Locale { Locale(identifier: language == "tr" ? "tr_TR" : "en_GB") }
  func t(_ tr: String, _ en: String) -> String { language == "tr" ? tr : en }
  var vault: Vault?
  var groups: [Grouping] = []
  var tasks: [Todo] = []
  var lanes: [Lane] = []
  var files: [Attachment] = []
  var templates: [TaskTemplate] = []
  var views: [SavedView] = []
  var dependencies: Set<Dependency> = []
  var templateEditor: TaskTemplate?
  var viewEditor: SavedView?
  var tagFilter = ""
  var dueFilter = DueFilter.any
  var activeView: String?
  var reminderTarget: ReminderTarget?
  var reminderSync: Task<Void, Never>?
  var importing: [String: Int] = [:]
  var page: Page = .start
  var searchPresented = false
  var searchFocusToken = 0
  var selected: String?
  var editor: Editor?
  var removal: Removal?
  var error: String?
  var collapsed = Set<String>()
  var mode = LayoutMode.board
  var projectTab = ProjectTab.overview
  var project: Grouping? {
    guard let g = group(page.groupID), g.parent == nil else { return nil }
    return g
  }
  func showMode(_ layout: LayoutMode) {
    if project != nil { selectTab(layout == .calendar ? .calendar : .tasks) }
    mode = layout
  }
  func selectTab(_ tab: ProjectTab) {
    selected = nil
    projectTab = tab
    clearFilters()
    if tab == .tasks { mode = .list }
    if tab == .calendar { mode = .calendar }
  }
  func updateNotes(_ value: String, for id: String) {
    guard let i = groups.firstIndex(where: { $0.id == id }), groups[i].notes != value else {
      return
    }
    perform { v in
      var updated = groups[i]
      updated.notes = value
      try v.save(updated)
      groups[i] = updated
    }
  }
  var search = ""
  var unassignedOnly = false
  var hideDone = false
  var priorityFilter = -1
  var month = Date()
  var now = Date()
  var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2
    return c
  }
  var active: Todo? { tasks.first { $0.id == selected } }
  func group(_ id: String?) -> Grouping? { groups.first { $0.id == id } }
  func path(_ id: String?) -> [Grouping] {
    guard let current = group(id) else { return [] }
    if let parent = group(current.parent) { return [parent, current] }
    return [current]
  }
  func name(_ page: Page) -> String {
    switch page {
    case .start: t("Projeler", "Projects")
    case .search: t("Tüm görevlerde ara", "Search all tasks")
    case .group(let id): group(id)?.name ?? ""
    }
  }
  func label(_ lane: Lane) -> String {
    if !lane.name.isEmpty { return lane.name }
    switch lane.id {
    case "done": return t("Tamamlandı", "Done")
    case "doing": return t("Yapılıyor", "In progress")
    default: return t("Sırada", "To do")
    }
  }
  var priorities: [String] {
    [t("Yok", "None"), t("Düşük", "Low"), t("Orta", "Medium"), t("Yüksek", "High")]
  }
  var visible: [Todo] {
    var scope = Set<String>()
    if let root = page.groupID {
      scope.insert(root)
      if project != nil { scope.formUnion(groups.filter { $0.parent == root }.map(\.id)) }
    }
    let candidates = page == .search ? matchingTasks(search) : tasks
    return candidates.filter { task in
      guard dueFilter.includes(task.due, now: now, calendar: calendar),
        tagFilter.isEmpty
          || tags(of: task).contains(where: {
            $0.localizedCaseInsensitiveCompare(tagFilter) == .orderedSame
          })
      else { return false }
      if hideDone && task.done || priorityFilter >= 0 && task.priority != priorityFilter {
        return false
      }
      switch page {
      case .start: return false
      case .group: return scope.contains(task.groupID ?? "")
      case .search:
        return !unassignedOnly || task.groupID == nil
      }
    }
  }

  func navigate(_ target: Page) {
    searchPresented = false
    let leavingProject = project != nil
    page = target
    projectTab = .overview
    if leavingProject || target.groupID != nil { mode = .board }
    selected = nil
    search = ""
    unassignedOnly = false
    clearFilters()
    month = Date()
    if target == .search { mode = .list }
  }

  func openSearch() {
    guard vault != nil, editor == nil, templateEditor == nil, viewEditor == nil,
      removal == nil, error == nil else { return }
    searchFocusToken += 1
    searchPresented = true
  }

  func openResult(_ task: Todo) {
    let destination = group(task.groupID)
    navigate(destination.map { .group($0.id) } ?? .search)
    if let destination {
      collapsed.remove(destination.parent ?? destination.id)
      if destination.parent == nil { selectTab(.tasks) }
    }
    selected = task.id
  }

  func matchingTasks(_ query: String) -> [Todo] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return tasks }
    let language = locale
    func matches(_ value: String) -> Bool {
      value.range(of: text, options: [.caseInsensitive, .diacriticInsensitive], locale: language) != nil
    }
    let groupsMatched = Set(groups.filter { matches($0.name) }.map(\.id))
    let children = groups.filter { groupsMatched.contains($0.parent ?? "") }.map(\.id)
    let locations = groupsMatched.union(children)
    let attached = Set(files.filter { matches($0.name) }.map(\.todoID))
    var titles: [Todo] = []
    var others: [Todo] = []
    for task in tasks {
      if matches(task.title) {
        titles.append(task)
      } else if attached.contains(task.id) || locations.contains(task.groupID ?? "")
        || matches(task.detail) || matches(task.tags) || matches(task.notes)
        || task.steps.contains(where: { matches($0.name) }) {
        others.append(task)
      }
    }
    return titles + others
  }

  private var landingPage: Page {
    if let first = groups.first(where: { $0.parent == nil }) { return .group(first.id) }
    return tasks.isEmpty ? .start : .search
  }

  func closeVault() {
    navigate(.start)
    reminderSync?.cancel()
    reminderSync = nil
    groups = []
    tasks = []
    lanes = []
    files = []
    templates = []
    views = []
    dependencies = []
    templateEditor = nil
    viewEditor = nil
    editor = nil
    importing.removeAll()
    vault = nil
    defaults.removeObject(forKey: "lastVault")
  }
  func restore() {
    if vault == nil, let url = defaults.url(forKey: "lastVault") {
      open(url, create: false)
    }
  }
  func choose(create: Bool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = create
    panel.prompt = create ? t("Kasa oluştur", "Create vault") : t("Kasa aç", "Open vault")
    panel.message =
      create
      ? t(
        "Yeni bir klasör oluşturun veya kasanın kaydedileceği klasörü seçin.",
        "Create a folder or choose the folder to store the vault.")
      : t("DoToday.sqlite içeren klasörü seçin.", "Choose the folder containing DoToday.sqlite.")
    if panel.runModal() == .OK, let url = panel.url { open(url, create: create) }
  }
  func open(_ url: URL, create: Bool) {
    do {
      let newVault = try Vault(folder: url, create: create)
      try load(newVault)
      vault = newVault
      importing.removeAll()
      defaults.set(url, forKey: "lastVault")
      collapsed.removeAll()
      navigate(landingPage)
      syncReminders()
    } catch { self.error = error.localizedDescription }
  }
  func openReminderVault(_ url: URL, taskID: String) {
    do {
      let targetVault = try Vault(folder: url, create: false)
      try load(targetVault)
      vault = targetVault
      importing.removeAll()
      defaults.set(url, forKey: "lastVault")
      collapsed.removeAll()
      navigate(landingPage)
      reminderTarget = nil
      guard let task = tasks.first(where: { $0.id == taskID }) else {
        error = t("Görev bulunamadı.", "Task not found.")
        return
      }
      navigate(task.groupID.map(Page.group) ?? .search)
      selected = taskID
      syncReminders()
    } catch { self.error = error.localizedDescription }
  }
  private func load(_ v: Vault) throws {
    let snapshot = try (v.all(Grouping.self), v.all(Lane.self), v.all(Todo.self), v.attachments())
    let planning = try (v.all(TaskTemplate.self), v.all(SavedView.self), v.dependencies())
    (groups, lanes, tasks, files) = snapshot
    (templates, views, dependencies) = planning
    if active == nil { selected = nil }
  }
  func perform(_ action: (Vault) throws -> Void) {
    guard let vault else { return }
    do { try action(vault) } catch { self.error = error.localizedDescription }
  }
  var categories: [Grouping] { groups.filter { $0.parent != nil } }
  var creationCategories: [Grouping] {
    if let current = group(page.groupID), current.parent != nil { return [current] }
    guard let root = group(page.groupID) else { return categories }
    return groups.filter { $0.parent == root.id }.sorted { $0.position < $1.position }
  }

  func newTask(lane: String = "queue", date: Date? = nil) {
    var task = Todo("", groupID: project == nil ? page.groupID : creationCategories.first?.id)
    task.lane = lane
    task.due = date
    task.priority = max(0, priorityFilter)
    task.tags = tagFilter
    editor = .task(task)
  }
  func save(_ value: Editor) {
    perform { v in
      switch value {
      case .group(var g):
        let isNew = group(g.id) == nil
        if isNew {
          g.position = (groups.filter { $0.parent == g.parent }.map(\.position).max() ?? -1) + 1
        }
        try v.save(g)
        try load(v)
        if isNew {
          if let parent = g.parent { collapsed.remove(parent) }
          if !(g.parent != nil && g.parent == project?.id && projectTab == .overview) {
            navigate(.group(g.id))
          }
        }
      case .lane(var l):
        if !lanes.contains(where: { $0.id == l.id }) {
          l.position = (lanes.last?.position ?? -1) + 1
        }
        try v.save(l)
        lanes = try v.all(Lane.self)
      case .task(let task):
        let prepared = try prepareTask(task)
        let added = try v.insertTask(prepared, attachments: [])
        finishCreation(prepared, added: added)
      }
      editor = nil
    }
  }
  private func prepareTask(_ value: Todo) throws -> Todo {
    guard group(value.groupID)?.parent != nil else { throw VaultError.categoryRequired }
    var task = value
    task.position = (tasks.last?.position ?? -1) + 1
    return task
  }

  func createTask(_ value: Todo, attachments: [URL]) async throws {
    guard let vault else { throw VaultError.invalid }
    let task = try prepareTask(value)
    let added = try await Task.detached(priority: .userInitiated) {
      try vault.insertTask(task, attachments: attachments)
    }.value
    guard self.vault === vault else { return }
    finishCreation(task, added: added)
    editor = nil
  }

  private func finishCreation(_ task: Todo, added: [Attachment]) {
    files.append(contentsOf: added)
    tasks.append(task)
    if task.reminder != nil { syncReminders() }
    if let destination = task.groupID, page != .search,
      !path(destination).contains(where: { $0.id == page.groupID })
    {
      navigate(.group(destination))
    }
    if project != nil && (projectTab == .overview || projectTab == .notes || projectTab == .files) {
      selectTab(.tasks)
    }
    selected = task.id
    if page == .search {
      search = ""
      unassignedOnly = false
    }
    if let due = task.due { month = due }
    if task.done { hideDone = false }
  }

  func update(_ value: Todo) {
    guard let i = tasks.firstIndex(where: { $0.id == value.id }), tasks[i] != value else { return }
    perform { v in
      let previous = tasks[i]
      if previous.successor != nil && value.lane != previous.lane { return }
      if previous.done && !value.done { return }
      if previous.groupID != value.groupID
        && path(previous.groupID).first?.id != path(value.groupID).first?.id
        && dependencies.contains(where: { $0.taskID == value.id || $0.requiresID == value.id })
      {
        error = t(
          "Başka projeye taşımadan önce görev bağlantılarını kaldırın.",
          "Remove task links before moving to another project.")
        return
      }
      if previous.done && !value.done { return }
      if !previous.done && value.done && isBlocked(value.id) {
        error = t("Önce beklediği görevleri tamamlayın.", "Complete its prerequisites first.")
        return
      }
      var item = value
      if let successorID = previous.successor,
        let successorIndex = tasks.firstIndex(where: { $0.id == successorID })
      {
        var successor = tasks[successorIndex]
        let calendar = Calendar.current
        let sourceDue = value.due ?? Date()
        if let component = recurrenceComponent(value.frequency),
          let due = calendar.date(byAdding: component, value: 1, to: sourceDue)
        {
          successor.due = due
          successor.reminder = value.reminder.flatMap {
            calendar.date(byAdding: component, value: 1, to: $0)
          }
        }
        successor.title = value.title
        successor.detail = value.detail
        successor.priority = value.priority
        successor.tags = value.tags
        successor.groupID = value.groupID
        successor.frequency = value.frequency
        successor.steps = value.steps.map { Step($0.name) }
        try v.change(successor)
        tasks[successorIndex] = successor
        files = try v.attachments()
      }
      let relocated =
        (tasks[i].title != value.title || tasks[i].groupID != value.groupID)
        && files.contains { $0.todoID == value.id }
      let changingLane = previous.lane != value.lane
      var persisted = value
      if changingLane {
        persisted.position =
          (tasks.filter { $0.lane == value.lane }.map(\.position).max() ?? -1) + 1
      }
      if let next = try v.change(persisted) {
        item.successor = next.id
        tasks.append(next)
        files = try v.attachments()
      } else if relocated {
        files = try v.attachments()
      }
      item.position = persisted.position
      tasks[i] = item
      if (previous.reminder != nil || item.reminder != nil)
        && (previous.reminder != item.reminder || previous.done != item.done
          || previous.privateReminder != item.privateReminder || previous.title != item.title)
      {
        syncReminders()
      }
    }
  }
  func binding<T>(_ task: Todo, _ key: WritableKeyPath<Todo, T>) -> Binding<T> {
    Binding(
      get: { (self.tasks.first { $0.id == task.id } ?? task)[keyPath: key] },
      set: { value in
        guard var current = self.tasks.first(where: { $0.id == task.id }) else { return }
        current[keyPath: key] = value
        self.update(current)
      })
  }
  func toggle(_ task: Todo) {
    var item = task
    item.lane = task.done ? "queue" : "done"
    update(item)
  }
  func delete(_ removal: Removal) {
    perform { v in
      let ancestors = path(page.groupID).dropLast()
      switch removal {
      case .group(let g): try v.delete(g)
      case .lane(let l): try v.delete(l)
      case .task(let t): try v.delete(t)
      case .file(let f): try v.remove(f)
      case .view(let view):
        try v.delete(view)
        if activeView == view.id { clearFilters() }
      }
      try load(v)
      syncReminders()
      if let id = page.groupID, group(id) == nil {
        let parent = ancestors.last { group($0.id) != nil }
        navigate(parent.map { .group($0.id) } ?? landingPage)
      }
    }
  }
  func move<T: Entry>(_ list: [T], id: String, to target: String?) {
    guard id != target, let from = list.firstIndex(where: { $0.id == id }) else { return }
    var sorted = list
    let row = sorted.remove(at: from)
    sorted.insert(
      row, at: target.flatMap { dest in list.firstIndex { $0.id == dest } } ?? sorted.count)
    perform { v in
      if tasks.contains(where: { $0.id == id }) && isBlocked(id) { return }
      try v.reorder(sorted)
      try load(v)
    }
  }

  func reorderGroups(_ siblings: [Grouping], id: String, before target: String?) {
    guard let from = siblings.firstIndex(where: { $0.id == id }), id != target else { return }
    var ordered = siblings
    let item = ordered.remove(at: from)
    ordered.insert(
      item,
      at: target.flatMap { value in ordered.firstIndex { $0.id == value } } ?? ordered.endIndex)
    persistGroupOrder(ordered, projects: false)
  }

  func reorderProjects(_ siblings: [Grouping], id: String, before target: String?) {
    guard let from = siblings.firstIndex(where: { $0.id == id }), id != target else { return }
    var ordered = siblings
    let item = ordered.remove(at: from)
    ordered.insert(
      item,
      at: target.flatMap { value in ordered.firstIndex { $0.id == value } } ?? ordered.endIndex)
    persistGroupOrder(ordered, projects: true)
  }

  func persistGroupOrder(_ ordered: [Grouping], projects: Bool) {
    perform { vault in
      let current = try vault.all(Grouping.self)
      var updated = current
      for (i, item) in ordered.enumerated() {
        guard let offset = updated.firstIndex(where: { $0.id == item.id }) else { continue }
        updated[offset].position = i
      }
      let changed = Set(ordered.map(\.id))
      let remainder = current.filter { !changed.contains($0.id) }
      var records = updated.filter { changed.contains($0.id) }.sorted { $0.position < $1.position }
      records.append(contentsOf: remainder)
      try vault.reorder(records)
      groups = try vault.all(Grouping.self)
    }
  }

  func insertionTarget(in siblings: [Grouping], id: String, after: Bool) -> String? {
    guard let index = siblings.firstIndex(where: { $0.id == id }) else { return nil }
    if after {
      let next = siblings.index(after: index)
      return next < siblings.endIndex ? siblings[next].id : nil
    }
    return id
  }

  func drop(_ id: String, lane: String? = nil, target: String? = nil, date: Date? = nil) -> Bool {
    guard let current = tasks.first(where: { $0.id == id }) else { return false }
    guard !isBlocked(id) || lane == nil || lane == current.lane,
      current.successor == nil || lane == nil || lane == current.lane
    else { return false }
    var task = current
    if let lane, current.lane != lane {
      guard !isBlocked(id) else { return false }
      task.lane = lane
    }
    if let date { task.due = date }
    update(task)
    let blocked = dependencies.contains { edge in
      edge.taskID == id && tasks.first(where: { $0.id == edge.requiresID })?.done == false
    }
    if date == nil && !blocked && current.successor == nil {
      move(tasks, id: id, to: target)
    }
    return tasks.first(where: { $0.id == id })?.lane == task.lane
      && tasks.first(where: { $0.id == id })?.due == task.due
  }

  func isBlocked(_ id: String) -> Bool {
    dependencies.contains { edge in
      edge.taskID == id && tasks.first(where: { $0.id == edge.requiresID })?.done == false
    }
  }

  func recurrenceComponent(_ frequency: Frequency) -> Calendar.Component? {
    switch frequency {
    case .none: nil
    case .daily: .day
    case .weekly: .weekOfYear
    case .monthly: .month
    case .yearly: .year
    }
  }
}
