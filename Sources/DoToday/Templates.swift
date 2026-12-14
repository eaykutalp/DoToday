import SwiftUI
import VaultKit

struct TemplateEditor: View {
  @Environment(Workspace.self) var w
  @Environment(\.dismiss) var dismiss
  @State var draft: TaskTemplate
  @State private var message = ""
  @State private var deleting = false
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text(w.t("Görev şablonu", "Task template")).font(.title2.bold())
      TextField(w.t("Şablon adı", "Template name"), text: $draft.name)
      Divider()
      TextField(w.t("Görev başlığı", "Task title"), text: $draft.title)
      TextField(w.t("Açıklama", "Description"), text: $draft.detail, axis: .vertical).lineLimit(
        2...4)
      TextField(w.t("Etiketler", "Tags"), text: $draft.tags)
      Picker(w.t("Öncelik", "Priority"), selection: $draft.priority) {
        ForEach(0..<4) { i in Text(w.priorities[i]).tag(i) }
      }
      HStack {
        Toggle(
          w.t("Son tarih", "Due date"),
          isOn: Binding(get: { draft.days != nil }, set: { draft.days = $0 ? 3 : nil }))
        if let days = draft.days {
          Stepper(
            w.t("\(days) gün sonra", "In \(days) days"),
            value: Binding(get: { days }, set: { draft.days = $0 }), in: 0...3650)
        }
      }
      Text(w.t("Kontrol listesi · Her satıra bir madde", "Checklist · One item per line")).font(
        .headline)
      TextEditor(
        text: Binding(
          get: { draft.checklist.joined(separator: "\n") },
          set: { draft.checklist = $0.components(separatedBy: "\n") })
      ).frame(height: 92).padding(5).surface(.primary.opacity(0.035))
      if !message.isEmpty { Text(message).foregroundStyle(.red) }
      HStack {
        if w.templates.contains(where: { $0.id == draft.id }) {
          Button(w.t("Sil", "Delete"), role: .destructive) { deleting = true }
        }
        Spacer()
        Button(w.t("Vazgeç", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(w.t("Kaydet", "Save")) { commit(false) }.keyboardShortcut(.defaultAction)
          .disabled(
            [draft.name, draft.title].contains {
              $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
      }
    }.frame(width: 400).padding(22)
      .alert(w.t("Şablon silinsin mi?", "Delete template?"), isPresented: $deleting) {
        Button(w.t("Sil", "Delete"), role: .destructive) { commit(true) }
        Button(w.t("Vazgeç", "Cancel"), role: .cancel) {}
      }
  }
  func commit(_ remove: Bool) {
    guard let vault = w.vault else { return }
    do {
      draft.checklist = draft.checklist.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      if remove { try vault.delete(draft) } else { try vault.save(draft) }
      w.templates = try vault.all(TaskTemplate.self)
      dismiss()
    } catch { message = error.localizedDescription }
  }
}
struct TemplateMenu: View {
  @Environment(Workspace.self) var w
  @Binding var task: Todo
  @State private var pending: TaskTemplate?
  @State private var edit: TaskTemplate?
  var body: some View {
    Menu {
      ForEach(w.templates) { item in Button(item.name) { pending = item } }
      Divider()
      Menu(w.t("Şablonları düzenle", "Edit templates")) {
        ForEach(w.templates) { item in Button(item.name) { edit = item } }
      }
    } label: {
      Label(
        task.steps.isEmpty
          ? w.t("Şablon", "Template")
          : w.t("Şablon · \(task.steps.count) madde", "Template · \(task.steps.count) items"),
        systemImage: "doc.on.doc")
    }.fixedSize().font(.body)
      .sheet(item: $edit) { TemplateEditor(draft: $0) }
      .alert(
        w.t("Şablon uygulansın mı?", "Apply template?"),
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
        presenting: pending
      ) { item in
        Button(w.t("Uygula", "Apply")) { item.apply(to: &task, now: Date(), calendar: w.calendar) }
        Button(w.t("Vazgeç", "Cancel"), role: .cancel) {}
      } message: { item in
        Text(
          item.name + "\n"
            + w.t(
              "Başlık, açıklama, öncelik, etiketler ve kontrol listesi değişecek.",
              "Replaces title, description, priority, tags and checklist.")
            + (item.days.map { w.t(" Son tarih \($0) gün sonra.", " Due in \($0) days.") } ?? ""))
      }
  }
}
