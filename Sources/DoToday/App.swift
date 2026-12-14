import SwiftUI
import VaultKit

extension View {
  func surface(_ fill: Color, border: Color = .primary.opacity(0.10), radius: CGFloat = 10)
    -> some View
  {
    background(fill, in: RoundedRectangle(cornerRadius: radius))
      .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border))
  }
  func toolButton() -> some View {
    frame(width: 32, height: 29).contentShape(Rectangle()).surface(
      .primary.opacity(0.015), radius: 7)
  }
}

@main struct DoTodayApp: App {
  @NSApplicationDelegateAdaptor(NotificationDelegate.self) var delegate
  @Environment(\.openWindow) var openWindow
  private var w: Workspace { delegate.workspace }
  var body: some Scene {
    Window("DoToday", id: "main") {
      Root().environment(w)
        .environment(\.locale, w.locale)
        .modifier(ThemeModifier(preferences: w.appearance))
        .preferredColorScheme(w.preferredScheme)
        .frame(minWidth: 940, minHeight: 600)
        .onAppear {
          delegate.showWindow = { openWindow(id: "main") }
          w.restore()
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
        }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1380, height: 850)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button(w.t("Yeni görev", "New task")) { w.newTask() }.keyboardShortcut("n").disabled(
          w.vault == nil || w.searchPresented)
        Button(w.t("Yeni proje", "New project")) { w.editor = .group(Grouping("")) }
          .keyboardShortcut("n", modifiers: [.shift, .command]).disabled(w.vault == nil || w.searchPresented)
        Divider()
        VaultButtons().environment(w)
      }
      CommandMenu(w.t("Görevler", "Tasks")) {
        Button(w.t("Ara", "Search")) { w.openSearch() }.keyboardShortcut("k")
          .disabled(w.vault == nil)
        Divider()
        ForEach(LayoutMode.allCases, id: \.self) { mode in
          Button(w.modeName(mode)) { w.showMode(mode) }.keyboardShortcut(
            KeyEquivalent(Character(String(mode.rawValue + 1)))).disabled(w.searchPresented)
        }
        Divider()
        Button(w.t("Tamamlanma durumunu değiştir", "Toggle completion")) {
          if let task = w.active { w.toggle(task) }
        }
        .keyboardShortcut(.return, modifiers: .command).disabled(w.active == nil || w.searchPresented)
        Button(w.t("Görevi sil", "Delete task")) {
          if let task = w.active { w.removal = .task(task) }
        }
        .keyboardShortcut(.delete, modifiers: .command).disabled(w.active == nil || w.searchPresented)
      }
    }
    Settings {
      AppearanceView().environment(w).environment(\.locale, w.locale)
        .modifier(ThemeModifier(preferences: w.appearance))
        .preferredColorScheme(w.preferredScheme)
    }
    .windowResizability(.contentSize)
  }
}

struct PanelDivider: View {
  var body: some View {
    Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
      .ignoresSafeArea(.container, edges: .top).accessibilityHidden(true)
  }
}

struct Root: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
  var body: some View {
    @Bindable var w = w
    HStack(spacing: 0) {
      if let vault = w.vault {
        Sidebar(folder: vault.folder).frame(width: 222)
        PanelDivider()
        if w.page == .start {
          ContentUnavailableView {
            Label(
              w.t("İlk projeni oluştur", "Create your first project"),
              systemImage: "folder.badge.plus")
          } description: {
            Text(
              w.t(
                "Görevlerini projeler ve kategoriler altında düzenle.",
                "Organize tasks into projects and categories."))
          } actions: {
            Button(w.t("Yeni proje", "New project")) { w.editor = .group(Grouping("")) }
              .buttonStyle(.borderedProminent).tint(design.control)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          MainArea()
        }
        if let task = w.active {
          PanelDivider()
          Inspector(task: task).id(task.id).frame(width: 330)
        }
      } else {
        VStack(spacing: 22) {
          Image(systemName: "checkmark.square.fill").font(.system(size: 56)).foregroundStyle(
            design.accent)
          Text("DoToday").font(.system(size: 34, weight: .bold))
          Text(
            w.t(
              "Görevlerinizi bu Mac’te bir kasada saklayın.",
              "Keep your tasks in a local vault on this Mac.")
          ).foregroundStyle(.secondary)
          HStack { VaultButtons() }.controlSize(.large)
          AppearanceLink()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .background(design.canvas)
    .disabled(w.searchPresented)
    .accessibilityHidden(w.searchPresented)
    .overlay {
      if w.searchPresented { QuickSearch() }
    }
    .onDisappear { w.searchPresented = false }
    .modifier(ReminderRouting())
    .onReceive(timer) { date in if !w.calendar.isDate(date, inSameDayAs: w.now) { w.now = date } }
    .sheet(item: $w.viewEditor) { ViewEditor(draft: $0) }
    .sheet(item: $w.templateEditor) { TemplateEditor(draft: $0) }
    .sheet(item: $w.editor) { value in
      if case .task(let task) = value, !w.creationCategories.isEmpty {
        NewTaskSheet(task: task)
      } else {
        EditorSheet(value: value)
      }
    }
    .alert(
      w.t("Kalıcı olarak silinsin mi?", "Delete permanently?"),
      isPresented: Binding(get: { w.removal != nil }, set: { if !$0 { w.removal = nil } }),
      presenting: w.removal
    ) { pending in
      Button(w.t("Sil", "Delete"), role: .destructive) { w.delete(pending) }
      Button(w.t("Vazgeç", "Cancel"), role: .cancel) {}
    } message: { pending in
      switch pending {
      case .group(let g):
        Text(
          g.name
            + (g.parent == nil
              ? w.t(
                " ve tüm kategorileri, görevleri ve ekleri silinecek.",
                " and all its categories, tasks and files will be deleted.")
              : w.t(
                " ve içindeki görevler ve ekler silinecek.",
                " and its tasks and files will be deleted.")) + w.impact(pending))
      case .lane:
        Text(w.t("Görevler ilk sütuna taşınacak.", "Tasks will move to the first column."))
      case .task(let item):
        Text(
          item.title + w.t(" ve ekleri silinecek.", " and its attachments will be deleted.")
            + w.impact(pending))
      case .view(let view): Text(view.name)
      case .file(let file): Text(file.name)
      }
    }
    .alert(
      "DoToday", isPresented: Binding(get: { w.error != nil }, set: { if !$0 { w.error = nil } })
    ) {
      Button(w.t("Tamam", "OK")) { w.error = nil }
    } message: {
      Text(w.error ?? "")
    }
  }
}
struct VaultButtons: View {
  @Environment(Workspace.self) var w
  var body: some View {
    Button(w.t("Yeni kasa", "New vault")) { w.choose(create: true) }.keyboardShortcut(
      "n", modifiers: [.command, .option])
    Button(w.t("Kasa aç", "Open vault")) { w.choose(create: false) }.keyboardShortcut("o")
  }
}
extension Workspace {
  func modeName(_ mode: LayoutMode) -> String {
    [t("Pano", "Board"), t("Liste", "List"), t("Takvim", "Calendar")][mode.rawValue]
  }
}
