import SwiftUI
import VaultKit

struct ProjectFiles: View {
  @Environment(Workspace.self) var w
  @Environment(\.design) var design
  let project: Grouping
  @State private var query = ""
  var body: some View {
    let owners = Dictionary(uniqueKeysWithValues: w.visible.map { ($0.id, $0) })
    let matches = w.files.filter { file in
      (file.projectID == project.id || owners[file.todoID ?? ""] != nil)
        && (query.isEmpty || file.path.localizedCaseInsensitiveContains(query))
    }
    VStack(spacing: 12) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(
          w.t("Dosya, görev veya kategori ara", "Search files, tasks or categories"), text: $query
        ).textFieldStyle(.plain)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain)
        }
        Text(String(matches.count)).foregroundStyle(.secondary)
        Button {
          AttachmentActions.choose(w, owner: project.id, project: true)
        } label: {
          Label(w.t("Dosya ekle", "Attach file"), systemImage: "paperclip")
        }
      }.padding(9).surface(.primary.opacity(0.02))
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 13) {
          ForEach(matches) { file in
            VStack(alignment: .leading, spacing: 5) {
              if let task = owners[file.todoID ?? ""] {
                Button {
                  w.selected = task.id
                } label: {
                  Label(
                    (w.path(task.groupID).dropFirst().map(\.name) + [task.title]).joined(
                      separator: "  /  "), systemImage: "checkmark.square"
                  ).lineLimit(1)
                }.buttonStyle(.plain).foregroundStyle(design.accent)
              } else {
                Button {
                  w.selectTab(.notes)
                } label: {
                  Label(w.t("Proje notları", "Project notes"), systemImage: "note.text")
                }.buttonStyle(.plain)
              }
              AttachmentRow(file: file, library: true) { AttachmentActions.export(w, file) }.id(
                file.path)
            }
          }
        }.padding(2)
      }.overlay {
        if matches.isEmpty {
          ContentUnavailableView(w.t("Dosya bulunamadı", "No files found"), systemImage: "folder")
        }
      }
    }
  }
}
