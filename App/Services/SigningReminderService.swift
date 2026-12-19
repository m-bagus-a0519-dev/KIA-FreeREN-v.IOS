import Foundation
import UserNotifications

@MainActor
final class SigningReminderService: ObservableObject {
    @Published private(set) var lastResetDate: Date

    private let defaultsKey = "WebAppRuntime.signingResetDate"
    private static let reminderIDs = ["signing-day-5", "signing-day-6"]

    init() {
        let saved = UserDefaults.standard.object(forKey: defaultsKey) as? Date
        var reset = saved ?? Date()
        // SideStore/AltStore re-signs by reinstalling the bundle: a newer bundle date means a fresh 7-day window.
        if let bundleDate = Self.bundleInstallDate(), bundleDate > reset {
            reset = bundleDate
        }
        self.lastResetDate = reset
        UserDefaults.standard.set(reset, forKey: defaultsKey)
    }

    var daysRemaining: Int {
        let elapsed = Date().timeIntervalSince(lastResetDate) / 86400
        return max(0, 7 - Int(elapsed.rounded(.down)))
    }

    var expiryDate: Date {
        lastResetDate.addingTimeInterval(7 * 86400)
    }

    func resetSevenDayTimer() {
        lastResetDate = Date()
        UserDefaults.standard.set(lastResetDate, forKey: defaultsKey)
        rescheduleReminders()
    }

    /// Always re-computes reminders relative to `lastResetDate` (not relative to "now").
    func rescheduleReminders() {
        let reset = lastResetDate
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.removePendingNotificationRequests(withIdentifiers: Self.reminderIDs)

            let plan: [(String, Double, String)] = [
                ("signing-day-5", 5, "Masa aktif WebRuntime tersisa 2 hari. Pastikan SideStore melakukan refresh via Wi-Fi."),
                ("signing-day-6", 6, "Masa aktif WebRuntime berakhir besok! Buka SideStore sekarang agar aplikasi tidak terkunci.")
            ]
            for (id, day, body) in plan {
                let interval = reset.addingTimeInterval(day * 86400).timeIntervalSinceNow
                guard interval > 60 else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Pengingat Signing WebRuntime"
                content.body = body
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }

    private static func bundleInstallDate() -> Date? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: Bundle.main.bundlePath)
        return attrs?[.modificationDate] as? Date
    }
}
