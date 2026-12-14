import SwiftUI
import VaultKit

struct MonthView: View {
  @Environment(\.design) private var design
  @Environment(Workspace.self) var w
  let items: [Todo]
  var body: some View {
    let cal = w.calendar
    let start = cal.dateInterval(of: .month, for: w.month)!.start
    let offset = (cal.component(.weekday, from: start) + 5) % 7
    let count = cal.range(of: .day, in: .month, for: start)!.count
    let dated = Dictionary(grouping: items.filter { $0.due != nil }) {
      cal.startOfDay(for: $0.due!)
    }
    let noDate = items.filter { $0.due == nil }
    VStack(spacing: 10) {
      HStack {
        Button {
          shift(-1)
        } label: {
          Image(systemName: "chevron.left")
        }
        Text(start.formatted(.dateTime.month(.wide).year().locale(w.locale))).font(.headline)
        Button {
          shift(1)
        } label: {
          Image(systemName: "chevron.right")
        }
        Spacer()
        Button(w.t("Bugün", "Today")) { w.month = Date() }
      }
      let columns = Array(
        repeating: GridItem(.flexible(minimum: 1), spacing: 3, alignment: .top), count: 7)
      LazyVGrid(columns: columns) {
        ForEach(0..<7) { i in
          Text(
            w.t(
              ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"][i],
              ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][i])
          ).font(.caption)
        }
      }
      ScrollView {
        LazyVGrid(columns: columns, spacing: 3) {
          ForEach(0..<(offset + count), id: \.self) { n in
            if n < offset {
              Color.clear.frame(height: 1)
            } else {
              let date = cal.date(byAdding: .day, value: n - offset, to: start)!
              let today = cal.isDateInToday(date)
              VStack(alignment: .leading, spacing: 4) {
                Button {
                  w.newTask(date: date)
                } label: {
                  Text(String(n - offset + 1)).font(.caption.bold()).monospacedDigit()
                    .frame(width: 22, height: 22)
                    .foregroundStyle(today ? design.ink : Color.primary)
                    .background(today ? design.fill : Color.clear, in: Circle()).frame(
                      maxWidth: .infinity, alignment: .leading
                    ).contentShape(Rectangle())
                }.buttonStyle(.plain).help(w.t("Görev ekle", "Add task"))
                ForEach(dated[date] ?? []) { task in
                  Button {
                    w.selected = task.id
                  } label: {
                    Text(task.title).font(.caption).lineLimit(2).strikethrough(task.done)
                      .frame(maxWidth: .infinity, alignment: .leading).padding(3)
                      .background(
                        (w.group(task.groupID).map { design.color($0.color) } ?? design.accent)
                          .opacity(w.selected == task.id ? 0.32 : 0.13),
                        in: RoundedRectangle(cornerRadius: 4))
                  }.buttonStyle(.plain).contextMenu { TaskMenu(task: task) }.draggable(task.id)
                    .modifier(FileTarget(owner: task.id))
                }
              }.padding(5).frame(
                maxWidth: .infinity, minHeight: design.compact ? 68 : 88, alignment: .topLeading
              )
              .surface(
                today ? design.selected : design.card,
                border: today ? design.accent : .primary.opacity(0.08), radius: 6
              )
              .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first else { return false }
                return w.drop(id, date: date)
              }
            }
          }
        }
        if !noDate.isEmpty {
          Text(w.t("Tarihsiz", "Unscheduled")).font(.headline).padding(.top)
          LazyVStack { ForEach(noDate) { TaskTile(task: $0, compact: true) } }
        }
      }
    }
  }
  func shift(_ amount: Int) {
    w.month = w.calendar.date(byAdding: .month, value: amount, to: w.month)!
  }
}
