import Foundation
import GRDB

package protocol Entry: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable
where ID == String {
  var position: Int { get set }
}

package struct Grouping: Entry, Hashable {
  package var id = UUID().uuidString
  package var parent: String?
  package var name: String
  package var summary = ""
  package var notes = ""
  package var icon = "folder"
  package var color = 0
  package var position = 0

  package init(_ name: String, parent: String? = nil) {
    self.name = name
    self.parent = parent
    if parent != nil { icon = "number" }
  }
}

package struct Lane: Entry, Hashable {
  package var id = UUID().uuidString
  package var name: String
  package var color = 0
  package var position = 0
  package init(_ name: String, id: String = UUID().uuidString, color: Int = 0) {
    self.name = name
    self.id = id
    self.color = color
  }
}

package struct Step: Codable, Identifiable, Hashable, Sendable {
  package var id = UUID().uuidString
  package var name: String
  package var done = false
  package init(_ name: String) { self.name = name }
}

package enum Frequency: String, Codable, CaseIterable, Sendable {
  case none, daily, weekly, monthly, yearly
  var component: Calendar.Component? {
    switch self {
    case .none: nil
    case .daily: .day
    case .weekly: .weekOfYear
    case .monthly: .month
    case .yearly: .year
    }
  }
}

package struct Todo: Entry, Hashable {
  package var id = UUID().uuidString
  package var groupID: String?
  package var title: String
  package var detail = ""
  package var lane = "queue"
  package var priority = 0
  package var tags = ""
  package var due: Date?
  package var reminder: Date?
  package var privateReminder: Bool?
  package var steps: [Step] = []
  package var notes = ""
  package var frequency = Frequency.none
  package var favorite = false
  package var position = 0
  package var successor: String?
  package var done: Bool { lane == "done" }

  package init(_ title: String, groupID: String? = nil) {
    self.title = title
    self.groupID = groupID
  }
}

package struct Attachment: FetchableRecord, Decodable, Identifiable, Sendable {
  package let id: String
  package let name: String
  package let todoID: String?
  package let projectID: String?
  package let path: String
}

package enum VaultError: LocalizedError {
  case invalid, occupied, protectedLane, categoryRequired, dependency, invalidParent
  package var errorDescription: String? {
    switch self {
    case .dependency: "Bağlantı döngüsü veya farklı proje / Circular link or different project"
    case .invalidParent:
      "Kategori yalnızca proje altında oluşturulabilir / Categories require a project as parent"
    case .categoryRequired: "Bir kategori seçin / Select a category"
    case .invalid: "Geçersiz kasa / Invalid vault"
    case .occupied: "Kasa zaten var / Vault already exists"
    case .protectedLane: "Varsayılan sütun / Default column"
    }
  }
}
