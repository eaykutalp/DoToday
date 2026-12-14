import SwiftUI
import VaultKit

struct DraftFiles {
  private(set) var urls: [URL] = []

  mutating func add(_ incoming: [URL]) -> Bool {
    guard !incoming.isEmpty, incoming.allSatisfy(\.isFileURL) else { return false }
    var seen = Set(urls.map { $0.standardizedFileURL.path })
    for url in incoming where seen.insert(url.standardizedFileURL.path).inserted {
      urls.append(url)
    }
    return true
  }

  mutating func remove(_ url: URL) {
    urls.removeAll { $0 == url }
  }
}

struct NewTaskSheet: View {
  @Environment(Workspace.self) var w
  @Environment(\.design) private var design
  @State private var task: Todo
  @State private var files: DraftFiles
  @State private var targeted = false
  @State private var saving = false
  @State private var message: String?
  @FocusState private var focused: Bool

  init(task: Todo, files: DraftFiles = DraftFiles()) {
    _task = State(initialValue: task)
    _files = State(initialValue: files)
  }

  private var cleanTitle: String { task.title.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var canSave: Bool {
    !saving && !cleanTitle.isEmpty && w.creationCategories.contains { $0.id == task.groupID }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Image(systemName: "checkmark.square").foregroundStyle(design.accent)
        Text(w.t("Yeni görev", "New task"))
        Spacer()
        if !w.templates.isEmpty { TemplateMenu(task: $task) }
      }.font(.title2.bold())
      TextField(w.t("Görev adı", "Task name"), text: $task.title)
        .controlSize(.large).focused($focused).onSubmit { save() }
      TextField(w.t("Açıklama", "Description"), text: $task.detail, axis: .vertical)
        .lineLimit(2...3).textFieldStyle(.plain).padding(10).surface(design.card, radius: 8)
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
        GridRow {
          Text(w.t("Kategori", "Category")).foregroundStyle(.secondary)
          CategoryPicker(selection: $task.groupID, categories: w.creationCategories).labelsHidden()
        }
        GridRow {
          Text(w.t("Durum", "Status")).foregroundStyle(.secondary)
          HStack(spacing: 12) {
            Picker(w.t("Durum", "Status"), selection: $task.lane) {
              ForEach(w.lanes) { lane in Text(w.label(lane)).tag(lane.id) }
            }.labelsHidden()
            Text(w.t("Öncelik", "Priority")).foregroundStyle(.secondary)
            Picker(w.t("Öncelik", "Priority"), selection: $task.priority) {
              ForEach(0..<4) { i in Text(w.priorities[i]).tag(i) }
            }.labelsHidden()
          }
        }
        GridRow {
          Text(w.t("Son tarih", "Due date")).foregroundStyle(.secondary)
          HStack {
            if let due = task.due {
              DatePicker(
                w.t("Son tarih", "Due date"),
                selection: Binding(get: { due }, set: { task.due = $0 }), displayedComponents: .date
              )
              .labelsHidden()
              Button {
                task.due = nil
              } label: {
                Image(systemName: "xmark.circle")
              }
              .buttonStyle(.plain).help(w.t("Tarihi kaldır", "Clear date"))
            } else {
              Button {
                task.due = Date()
              } label: {
                Label(w.t("Tarih ekle", "Add date"), systemImage: "calendar")
              }
            }
          }
        }
        GridRow {
          Text(w.t("Etiketler", "Tags")).foregroundStyle(.secondary)
          TextField(w.t("Virgülle ayır", "Separate with commas"), text: $task.tags)
        }
      }
      attachments
      if let message {
        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red).lineLimit(2)
          .help(message)
      }
      Divider()
      HStack {
        if saving {
          ProgressView().controlSize(.small)
          Text(w.t("Kaydediliyor…", "Saving…")).foregroundStyle(.secondary)
        }
        Spacer()
        Button(w.t("Vazgeç", "Cancel")) { w.editor = nil }.keyboardShortcut(.cancelAction)
        Button(w.t("Kaydet", "Save")) { save() }.keyboardShortcut(.defaultAction)
          .tint(design.control).disabled(!canSave)
      }
    }.padding(22).frame(width: 490)
      .background(design.canvas).disabled(saving).interactiveDismissDisabled(saving)
      .onAppear { focused = true }
      .dropDestination(for: URL.self) { urls, _ in
        guard !saving else { return false }
        return accept(urls)
      } isTargeted: {
        targeted = $0
      }
  }

  private var attachments: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(w.t("Dosya ekleri", "Attachments")).font(.headline)
        if !files.urls.isEmpty { Text(String(files.urls.count)).foregroundStyle(.secondary) }
        Spacer()
        Button {
          choose()
        } label: {
          Label(w.t("Dosya seç", "Choose files"), systemImage: "paperclip")
        }
        .buttonStyle(.plain).foregroundStyle(design.accent)
      }
      if !files.urls.isEmpty {
        ScrollView {
          LazyVStack(spacing: 4) {
            ForEach(files.urls, id: \.self) { url in
              HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
                  width: 20, height: 20)
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).help(url.path)
                Spacer()
                if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                  Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    .font(.caption).foregroundStyle(.secondary)
                }
                Button {
                  files.remove(url)
                  message = nil
                } label: {
                  Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).help(w.t("Listeden çıkar", "Remove from list"))
              }.padding(.horizontal, 9).frame(height: 32).surface(design.card, radius: 7)
            }
          }
        }.frame(height: CGFloat(min(3, files.urls.count) * 36 - 4))
      }
      Button {
        choose()
      } label: {
        Label(
          targeted
            ? w.t("Eklemek için bırakın", "Release to attach")
            : w.t("Dosyaları buraya sürükleyin", "Drop files here"), systemImage: "arrow.down.doc"
        )
        .foregroundStyle(targeted ? design.accent : Color.secondary)
        .frame(maxWidth: .infinity, minHeight: files.urls.isEmpty ? 55 : 38)
        .background(targeted ? design.selected : design.card, in: RoundedRectangle(cornerRadius: 9))
        .overlay(
          RoundedRectangle(cornerRadius: 9).strokeBorder(
            design.accent.opacity(targeted ? 1 : 0.4),
            style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [5, 4]))
        )
        .contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { _ = accept(panel.urls) }
  }

  private func accept(_ urls: [URL]) -> Bool {
    guard urls.allSatisfy({ $0.isFileURL && !$0.hasDirectoryPath }) else {
      message = w.t("Yalnızca dosya seçin.", "Choose files only.")
      return false
    }
    message = nil
    return files.add(urls)
  }

  private func save() {
    guard canSave else { return }
    var draft = task
    draft.title = cleanTitle
    let urls = files.urls
    message = nil
    saving = true
    Task {
      do { try await w.createTask(draft, attachments: urls) } catch {
        message = w.t("Kaydedilemedi. ", "Could not save. ") + error.localizedDescription
        saving = false
      }
    }
  }
}
