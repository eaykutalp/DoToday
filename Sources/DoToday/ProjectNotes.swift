import SwiftUI
import VaultKit

struct ProjectNotes: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let project: Grouping
  private static let detector = try? NSDataDetector(
    types: NSTextCheckingResult.CheckingType.link.rawValue)

  var links: [URL] {
    let text = project.notes
    let matches =
      Self.detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
    var seen = Set<URL>()
    return matches.compactMap { match in
      guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased()),
        seen.insert(url).inserted
      else { return nil }
      return url
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text(w.t("Proje notları", "Project notes")).font(.title3.bold())
        TextEditor(
          text: Binding(
            get: { w.group(project.id)?.notes ?? "" }, set: { w.updateNotes($0, for: project.id) })
        )
        .font(.body).scrollContentBackground(.hidden).frame(minHeight: 210)
        .overlay(alignment: .topLeading) {
          if project.notes.isEmpty {
            Text(w.t("Not yazın veya bir bağlantı yapıştırın…", "Write a note or paste a link…"))
              .foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
          }
        }.padding(14).surface(design.card)
        let urls = links
        if !urls.isEmpty {
          Text(w.t("Bağlantılar", "Links")).font(.headline)
          ForEach(urls, id: \.self) { url in
            Link(destination: url) { Label(url.absoluteString, systemImage: "link").lineLimit(1) }
          }
        }
        Divider().padding(.vertical, 6)
        AttachmentList(owner: project.id, project: true)
      }.padding(2)
    }
  }
}
