import SwiftUI
import UserNotifications
import VaultKit

struct ReminderTarget: Identifiable, Sendable {
  let path: String
  let id: String
}

@MainActor
final class NotificationDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate
{
  let workspace = Workspace()
  var showWindow: (() -> Void)?
  func applicationWillFinishLaunching(_ notification: Notification) {
    if Bundle.main.bundleURL.pathExtension == "app" {
      UNUserNotificationCenter.current().delegate = self
    }
  }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    let info = response.notification.request.content.userInfo
    guard let path = info["vault"] as? String, let id = info["task"] as? String else { return }
    await reveal(ReminderTarget(path: path, id: id))
  }
  func reveal(_ target: ReminderTarget) {
    showWindow?()
    NSApp.activate(ignoringOtherApps: true)
    workspace.restore()
    workspace.reminderTarget = target
    workspace.openReminder(target)
  }
}
extension Workspace {
  func routeReminder() {
    guard let target = reminderTarget, editor == nil, templateEditor == nil, viewEditor == nil
    else { return }
    if vault?.folder.standardizedFileURL.path == target.path { openReminder(target) }
  }
  func openReminder(_ target: ReminderTarget) {
    if vault?.folder.standardizedFileURL.path != target.path {
      openReminderVault(URL(fileURLWithPath: target.path), taskID: target.id)
      return
    }
    reminderTarget = nil
    guard vault?.folder.standardizedFileURL.path == target.path else { return }
    guard let task = tasks.first(where: { $0.id == target.id }) else {
      error = t("Görev bulunamadı.", "Task not found.")
      return
    }
    navigate(task.groupID.map(Page.group) ?? .search)
    selected = target.id
  }
  func syncReminders() {
    guard let vault, Bundle.main.bundleURL.pathExtension == "app" else { return }
    let path = vault.folder.standardizedFileURL.path
    let alerts = tasks.filter { !$0.done && ($0.reminder ?? .distantPast) > Date() }
    let previous = reminderSync
    let hidden = t("Görev hatırlatması", "Task reminder")
    reminderSync = Task {
      await previous?.value
      let center = UNUserNotificationCenter.current()
      let prefix = "dt." + Data(path.utf8).base64EncodedString() + "."
      let pending = await center.pendingNotificationRequests().filter {
        $0.identifier.hasPrefix(prefix)
      }
      let existing = pending.map(\.identifier)
      let desired = Set(alerts.map { prefix + $0.id })
      let stale = existing.filter { !desired.contains($0) }
      if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
      guard !alerts.isEmpty else { return }
      let status = await center.notificationSettings().authorizationStatus
      guard status == .authorized || status == .provisional else {
        if self.vault === vault {
          self.error = t(
            "Hatırlatmalar için Sistem Ayarları’ndan DoToday bildirimlerine izin verin.",
            "Allow DoToday notifications in System Settings.")
        }
        return
      }
      for task in alerts {
        guard let date = task.reminder, date > Date() else { continue }
        let body = task.privateReminder == true ? hidden : task.title
        if pending.contains(where: {
          $0.identifier == prefix + task.id && $0.content.body == body
            && ($0.content.userInfo["timestamp"] as? Double) == date.timeIntervalSince1970
        }) {
          continue
        }
        let content = UNMutableNotificationContent()
        content.title = "DoToday"
        content.body = body
        content.sound = .default
        content.userInfo = [
          "vault": path, "task": task.id, "timestamp": date.timeIntervalSince1970,
        ]
        let trigger = UNTimeIntervalNotificationTrigger(
          timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        do {
          try await center.add(
            UNNotificationRequest(identifier: prefix + task.id, content: content, trigger: trigger))
        } catch {
          if self.vault === vault { self.error = error.localizedDescription }
          break
        }
      }
    }
  }
}
struct ReminderControl: View {
  @Environment(Workspace.self) var w
  let task: Todo
  @State private var presented = false
  @State private var date = Date()
  @State private var hide = false
  @State private var requesting = false
  var body: some View {
    HStack {
      Button {
        date = task.reminder.flatMap { $0 > Date() ? $0 : nil } ?? Date().addingTimeInterval(3600)
        hide = task.privateReminder ?? false
        presented = true
      } label: {
        Label(
          task.reminder?.formatted(.dateTime.day().month().hour().minute().locale(w.locale))
            ?? w.t("Ekle", "Add"), systemImage: "bell"
        ).lineLimit(1)
      }.disabled(task.done).popover(isPresented: $presented) {
        VStack(alignment: .leading, spacing: 12) {
          Text(w.t("Hatırlatma", "Reminder")).font(.headline)
          DatePicker(
            "", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute]
          ).labelsHidden()
          Toggle(
            w.t("Bildirimde görev adını gizle", "Hide task title in notification"), isOn: $hide)
          HStack {
            Button(w.t("Vazgeç", "Cancel")) { presented = false }
            Spacer()
            Button(w.t("Kaydet", "Save")) { save() }.disabled(
              requesting
                || (w.calendar.dateInterval(of: .minute, for: date)?.start ?? date) <= Date())
          }
        }.padding().frame(width: 290)
      }
      if task.reminder != nil {
        Button {
          w.binding(task, \.reminder).wrappedValue = nil
        } label: {
          Image(systemName: "xmark.circle")
        }.buttonStyle(.plain).help(w.t("Hatırlatmayı kaldır", "Remove reminder"))
      }
    }
  }
  func save() {
    guard Bundle.main.bundleURL.pathExtension == "app" else {
      presented = false
      w.error = w.t("DoToday.app paketini açın.", "Open DoToday.app.")
      return
    }
    requesting = true
    let vault = w.vault
    Task {
      defer {
        requesting = false
        presented = false
      }
      do {
        guard
          try await UNUserNotificationCenter.current().requestAuthorization(options: [
            .alert, .sound,
          ])
        else {
          w.error = w.t(
            "Sistem Ayarları → Bildirimler → DoToday üzerinden izin verin.",
            "Allow DoToday in System Settings → Notifications.")
          return
        }
        guard w.vault === vault, var current = w.tasks.first(where: { $0.id == task.id }),
          !current.done
        else { return }
        current.reminder = w.calendar.dateInterval(of: .minute, for: date)?.start ?? date
        current.privateReminder = hide
        w.update(current)
      } catch { w.error = error.localizedDescription }
    }
  }
}
struct ReminderRouting: ViewModifier {
  @Environment(Workspace.self) var w
  func body(content: Content) -> some View {
    let ready = w.editor == nil && w.viewEditor == nil && w.templateEditor == nil
    content.onChange(of: ready) { _, value in if value { w.routeReminder() } }
      .alert(
        w.t("Hatırlatmanın kasası açılsın mı?", "Open reminder vault?"),
        isPresented: Binding(
          get: {
            ready && w.reminderTarget != nil
              && w.reminderTarget?.path != w.vault?.folder.standardizedFileURL.path
          }, set: { if !$0 { w.reminderTarget = nil } }), presenting: w.reminderTarget
      ) { target in
        Button(w.t("Aç", "Open")) { w.openReminder(target) }
        Button(w.t("Vazgeç", "Cancel"), role: .cancel) {}
      } message: { target in
        Text(target.path)
      }
  }
}
