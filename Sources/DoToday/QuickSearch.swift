import SwiftUI
import VaultKit

struct QuickSearch: View {
  @Environment(Workspace.self) private var w
  @Environment(\.design) private var design
  @State private var query = ""

  var body: some View {
    ZStack {
      Color.black.opacity(design.dark ? 0.4 : 0.22)
        .ignoresSafeArea()
        .onTapGesture { w.searchPresented = false }
      SearchPanel(query: $query, results: w.matchingTasks(query))
        .frame(width: 540)
        .padding(18)
        .background {
          RoundedRectangle(cornerRadius: 17).fill(design.card)
            .shadow(color: .black.opacity(0.19), radius: 32, y: 14)
        }
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.primary.opacity(0.1)))
    }
  }
}

private struct SearchPanel: View {
  @Environment(Workspace.self) private var w
  @Environment(\.design) private var design
  @Binding var query: String
  let results: [Todo]
  @State private var index = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(.secondary)
        SearchInput(text: $query, prompt: w.name(.search), token: w.searchFocusToken) { action in
          switch action {
          case .cancel: w.searchPresented = false
          case .up: index = max(0, index - 1)
          case .down: index = min(index + 1, max(0, results.count - 1))
          case .submit:
            if results.indices.contains(index) { w.openResult(results[index]) }
          }
        }
        .frame(height: 24)
        Button {
          w.searchPresented = false
        } label: {
          Image(systemName: "xmark").frame(width: 20, height: 20)
        }.buttonStyle(.plain).foregroundStyle(.secondary).help(w.t("Kapat", "Close"))
      }
      .padding(12).surface(design.canvas, border: design.accent.opacity(0.4), radius: 11)

      HStack {
        Text(query.isEmpty ? w.t("Görevler", "Tasks") : w.t("Arama sonuçları", "Search results"))
          .textCase(.uppercase).font(.caption.weight(.semibold)).tracking(0.6)
        Spacer()
        Text("\(results.count)").monospacedDigit()
      }.foregroundStyle(.secondary).padding(.horizontal, 6)

      ScrollViewReader { scroll in
        ScrollView {
          LazyVStack(spacing: 3) {
            ForEach(results.indices, id: \.self) { i in
              let task = results[i]
              let path = w.path(task.groupID)
              Button {
                w.openResult(task)
              } label: {
                HStack(spacing: 12) {
                  Image(
                    systemName: task.done ? "checkmark.circle.fill" : path.last?.icon ?? "square"
                  )
                  .font(.system(size: 16)).frame(width: 22)
                  .foregroundStyle(i == index ? design.accent : .secondary)
                  VStack(alignment: .leading, spacing: 3) {
                    Text(task.title).font(.body.weight(.semibold)).lineLimit(1)
                    Text(
                      path.isEmpty
                        ? w.t("Projesiz", "Unassigned") : path.map(\.name).joined(separator: " / ")
                    )
                    .foregroundStyle(.secondary).font(.callout).lineLimit(1)
                  }
                  Spacer()
                  if i == index { Image(systemName: "return").foregroundStyle(design.accent) }
                }
                .padding(.horizontal, 12).frame(height: 56)
                .background(
                  i == index ? design.accent.opacity(0.14) : .clear,
                  in: RoundedRectangle(cornerRadius: 9)
                )
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain).id(i)
              .onContinuousHover { phase in
                if case .active = phase, NSApp.currentEvent?.type == .mouseMoved, index != i {
                  index = i
                }
              }
            }
          }
        }
        .frame(height: 233)
        .overlay {
          if results.isEmpty {
            ContentUnavailableView(
              w.t("Görev bulunamadı", "No tasks found"), systemImage: "magnifyingglass")
          }
        }
        .onChange(of: query) {
          index = 0
          if !results.isEmpty { scroll.scrollTo(0, anchor: .top) }
        }
        .onChange(of: index) {
          if results.indices.contains(index) { scroll.scrollTo(index) }
        }
      }
      Divider()
      HStack {
        Text(w.t("↑ ↓  Seç     ↩  Aç     Esc  Kapat", "↑ ↓  Select     ↩  Open     Esc  Close"))
        Spacer()
        Button(w.t("Tüm sonuçları göster", "Show all results")) {
          w.navigate(.search)
          w.search = query
        }.buttonStyle(.plain).foregroundStyle(design.accent)
      }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 5)
    }
  }
}

// Route field-editor commands without intercepting keys in other windows or text fields.
struct SearchInput: NSViewRepresentable {
  enum Action { case up, down, submit, cancel }
  @Binding var text: String
  let prompt: String
  let token: Int
  let handle: (Action) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSTextField {
    let field = NSTextField()
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 17)
    field.usesSingleLineMode = true
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.delegate = context.coordinator
    return field
  }

  func updateNSView(_ field: NSTextField, context: Context) {
    let coordinator = context.coordinator
    coordinator.input = self
    field.placeholderString = prompt
    if field.stringValue != text { field.stringValue = text }
    guard coordinator.focusToken != token else { return }
    coordinator.focusToken = token
    DispatchQueue.main.async { [weak field] in
      guard let field, let window = field.window else { return }
      window.makeFirstResponder(field)
      field.selectText(nil)
    }
  }

  @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
    var input: SearchInput
    var focusToken: Int?
    init(_ input: SearchInput) { self.input = input }

    func controlTextDidChange(_ notification: Notification) {
      if let field = notification.object as? NSTextField { input.text = field.stringValue }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool
    {
      guard !textView.hasMarkedText() else { return false }
      switch command {
      case #selector(NSResponder.moveUp(_:)): input.handle(.up)
      case #selector(NSResponder.moveDown(_:)): input.handle(.down)
      case #selector(NSResponder.insertNewline(_:)): input.handle(.submit)
      case #selector(NSResponder.cancelOperation(_:)): input.handle(.cancel)
      default: return false
      }
      return true
    }
  }
}
