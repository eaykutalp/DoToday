import ImageIO
import QuickLook
import SwiftUI
import VaultKit

struct Inspector: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let task: Todo
  @State private var newStep = ""
  var body: some View {
    VStack(spacing: 14) {
      HStack(spacing: 16) {
        Spacer()
        Menu {
          TaskMenu(task: task)
        } label: {
          Image(systemName: "ellipsis")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        Button {
          w.selected = nil
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain).keyboardShortcut(.escape, modifiers: [])
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          HStack(alignment: .firstTextBaseline) {
            Check(task: task)
            TextField(
              w.t("Görev adı", "Task name"),
              text: Binding(
                get: { task.title },
                set: { name in
                  if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    field(\.title).wrappedValue = name
                  }
                }), axis: .vertical
            ).textFieldStyle(.plain).font(.system(size: 21, weight: .bold))
          }
          TextField(w.t("Açıklama ekle", "Add description"), text: field(\.detail), axis: .vertical)
            .textFieldStyle(.plain).lineLimit(2...).foregroundStyle(.secondary)
          properties
          DependencySection(task: task)
          Divider()
          checklist
          Divider()
          Text(w.t("Notlar", "Notes")).font(.headline)
          TextField(w.t("Not ekle", "Add a note"), text: field(\.notes), axis: .vertical)
            .textFieldStyle(.plain).lineLimit(5...).padding(10).surface(.primary.opacity(0.015))
          AttachmentList(owner: task.id)
        }.padding(2)
      }
    }.padding(17).frame(maxHeight: .infinity).background(design.card.opacity(0.56))
      .modifier(FileTarget(owner: task.id))
  }
  func field<T>(_ key: WritableKeyPath<Todo, T>) -> Binding<T> { w.binding(task, key) }
  func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    HStack {
      Text(title).foregroundStyle(.secondary).frame(width: 75, alignment: .leading)
      content().labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
    }
  }
  var properties: some View {
    VStack(spacing: 9) {
      row(w.t("Durum", "Status")) {
        Picker("", selection: field(\.lane)) {
          ForEach(w.lanes) { lane in Text(w.label(lane)).tag(lane.id) }
        }
      }
      row(w.t("Öncelik", "Priority")) {
        Picker("", selection: field(\.priority)) {
          ForEach(0..<4) { i in Text(w.priorities[i]).tag(i) }
        }
      }
      row(w.t("Son tarih", "Due date")) {
        if let date = task.due {
          HStack {
            DatePicker(
              "", selection: Binding(get: { date }, set: { field(\.due).wrappedValue = $0 }),
              displayedComponents: .date)
            Button {
              field(\.due).wrappedValue = nil
            } label: {
              Image(systemName: "xmark.circle")
            }.buttonStyle(.plain)
          }
        } else {
          Button(w.t("Tarih ekle", "Add date")) { field(\.due).wrappedValue = Date() }
        }
      }
      row(w.t("Hatırlat", "Remind")) { ReminderControl(task: task) }
      row(w.t("Kategori", "Category")) {
        CategoryPicker(selection: field(\.groupID), categories: w.categories)
      }
      row(w.t("Tekrar", "Repeat")) {
        Picker("", selection: field(\.frequency)) {
          ForEach(Frequency.allCases, id: \.self) { frequency in
            Text(repeatName(frequency)).tag(frequency)
          }
        }.disabled(task.done)
      }
      row(w.t("Etiketler", "Tags")) {
        TextField(w.t("Virgülle ayır", "Separate with commas"), text: field(\.tags))
      }
    }
  }
  func repeatName(_ frequency: Frequency) -> String {
    switch frequency {
    case .none: w.t("Yok", "None")
    case .daily: w.t("Her gün", "Daily")
    case .weekly: w.t("Her hafta", "Weekly")
    case .monthly: w.t("Her ay", "Monthly")
    case .yearly: w.t("Her yıl", "Yearly")
    }
  }
  var checklist: some View {
    VStack(spacing: 10) {
      HStack {
        Text(w.t("Kontrol listesi", "Checklist")).font(.headline)
        Spacer()
        Text("\(task.steps.filter(\.done).count) / \(task.steps.count)").foregroundStyle(.secondary)
      }
      if !task.steps.isEmpty {
        ProgressView(
          value: Double(task.steps.filter(\.done).count), total: Double(task.steps.count)
        )
        .controlSize(.small).tint(design.accent)
      }
      ForEach(task.steps) { step in
        HStack {
          Toggle("", isOn: stepBinding(step, \.done)).labelsHidden().tint(design.control)
          TextField("", text: stepBinding(step, \.name), axis: .vertical).textFieldStyle(.plain)
            .strikethrough(step.done)
          Button {
            field(\.steps).wrappedValue.removeAll { $0.id == step.id }
          } label: {
            Image(systemName: "minus.circle")
          }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
      }
      HStack {
        TextField(w.t("Alt görev ekle", "Add subtask"), text: $newStep).textFieldStyle(.plain)
          .onSubmit { addStep() }
        Button {
          addStep()
        } label: {
          Image(systemName: "plus")
        }.buttonStyle(.plain).disabled(newStep.isEmpty)
      }
    }
  }
  func stepBinding<T>(_ step: Step, _ key: WritableKeyPath<Step, T>) -> Binding<T> {
    Binding(
      get: { step[keyPath: key] },
      set: { value in
        var steps = field(\.steps).wrappedValue
        guard let i = steps.firstIndex(where: { $0.id == step.id }) else { return }
        steps[i][keyPath: key] = value
        field(\.steps).wrappedValue = steps
      })
  }
  func addStep() {
    let title = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty {
      field(\.steps).wrappedValue.append(Step(title))
      newStep = ""
    }
  }
}

struct AttachmentList: View {
  @Environment(Workspace.self) var w
  let owner: String
  var project = false
  private var working: Bool { w.importing[owner] != nil }
  var body: some View {
    VStack(spacing: 9) {
      HStack {
        Text(w.t("Dosya ekleri", "Attachments")).font(.headline)
        Spacer()
        if working { ProgressView().controlSize(.small) }
        Button {
          AttachmentActions.choose(w, owner: owner, project: project)
        } label: {
          Image(systemName: "paperclip")
        }.disabled(working).help(w.t("Dosya ekle", "Attach file"))
      }
      let files = w.files.filter { (project ? $0.projectID : $0.todoID) == owner }
      if !project && files.isEmpty {
        Label(w.t("Dosyaları buraya sürükleyin", "Drop files here"), systemImage: "arrow.down.doc")
          .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
          .overlay(
            RoundedRectangle(cornerRadius: 8).strokeBorder(
              .secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
      }
      ForEach(files) { file in
        AttachmentRow(file: file) { AttachmentActions.export(w, file) }.id(file.path)

      }
    }
  }
}
enum AttachmentActions {
  @MainActor static func choose(_ w: Workspace, owner: String, project: Bool) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { w.importFiles(panel.urls, owner: owner, project: project) }
  }
  @MainActor static func export(_ w: Workspace, _ file: Attachment) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = file.name
    guard let vault = w.vault, panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      do { try await Task.detached { try vault.export(file, to: url) }.value } catch {
        w.error = error.localizedDescription
      }
    }
  }
}

struct AttachmentRow: View {
  @Environment(Workspace.self) var w
  @Environment(\.design) var design
  let file: Attachment
  var library = false
  let export: () -> Void
  @State private var missing = false
  @State private var preview: URL?
  @State private var icon: NSImage?
  @State private var size = ""
  @State private var previewSource: URL?
  @State private var modified: Date?
  @State private var hovered = false

  var body: some View {
    HStack(spacing: 5) {
      Button {
        resolve { url in
          if !NSWorkspace.shared.open(url) {
            w.error = w.t("Dosya açılamadı.", "Unable to open the file.")
          }
        }
      } label: {
        HStack(spacing: 7) {
          if let icon {
            Image(nsImage: icon).resizable().scaledToFit().frame(
              width: library ? 38 : 25, height: library ? 38 : 25)
          } else {
            Image(systemName: "doc").frame(width: 25, height: 25)
          }
          VStack(alignment: .leading, spacing: 3) {
            Text(file.name).lineLimit(1).truncationMode(.middle)
            Text(size).font(.caption).foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.help(file.name)
      if missing {
        Button(w.t("Yeniden bağla", "Relink")) { relink() }.foregroundStyle(design.accent)
      } else {
        Button {
          showPreview()
        } label: {
          symbol("eye")
        }
        .keyboardShortcut(hovered && preview == nil ? KeyboardShortcut(.space, modifiers: []) : nil)
        .help(w.t("Hızlı Bak · Boşluk", "Quick Look · Space"))
        Button {
          resolve { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
        } label: {
          symbol("folder").foregroundStyle(design.accent)
        }
        .help(w.t("Finder’da göster", "Show in Finder"))
        Button(action: export) { symbol("square.and.arrow.down") }
          .help(w.t("Farklı kaydet", "Save as"))
      }
      Button {
        w.removal = .file(file)
      } label: {
        symbol("trash")
      }
      .help(w.t("Eki sil", "Delete attachment"))
    }
    .buttonStyle(.plain).padding(7).surface(hovered ? design.selected : design.card, radius: 8)
    .focusable().onKeyPress(.space) {
      showPreview()
      return .handled
    }
    .onHover { hovered = $0 }
    .quickLookPreview($preview)
    .onAppear { updateDetails() }
    .task(id: modified) {
      guard let previewSource, library else { return }
      let thumb = await Task.detached(priority: .utility) {
        guard let source = CGImageSourceCreateWithURL(previewSource as CFURL, nil) else {
          return nil as CGImage?
        }
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 80,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      }.value
      if let thumb, !Task.isCancelled { icon = NSImage(cgImage: thumb, size: .zero) }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in updateDetails() }
  }

  func symbol(_ name: String) -> some View {
    Image(systemName: name).frame(width: 21, height: 27).contentShape(Rectangle())
  }
  func resolve(_ action: (URL) -> Void) {
    w.perform { vault in try action(vault.fileURL(file)) }
  }
  func showPreview() { resolve { preview = $0 } }
  func relink() {
    let panel = NSOpenPanel()
    panel.message = w.t(
      "Seçilen dosyanın bir kopyası kasaya eklenecek.",
      "A copy of the selected file will be added to the vault.")
    panel.prompt = w.t("Yeniden bağla", "Relink")
    guard let vault = w.vault, panel.runModal() == .OK, let url = panel.url else { return }
    Task {
      do {
        try await Task.detached { try vault.reconnect(file, source: url) }.value
        guard w.vault === vault else { return }
        w.files = try vault.attachments()
        updateDetails()
      } catch { w.error = error.localizedDescription }
    }
  }
  func updateDetails() {
    guard let url = try? w.vault?.fileURL(file),
      let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    else {
      previewSource = nil
      modified = nil
      missing = true
      icon = nil
      size = w.t("Dosya bulunamadı", "File not found")
      return
    }
    missing = false
    let date = try? url.resourceValues(forKeys: [.contentModificationDateKey])
      .contentModificationDate
    if icon == nil || modified != date {
      icon = NSWorkspace.shared.icon(forFile: url.path)
      if library {
        previewSource = url
        modified = date
      }
    }
    size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    if library, let date {
      size +=
        "  ·  " + date.formatted(.dateTime.day().month().year().hour().minute().locale(w.locale))
    }
  }
}
