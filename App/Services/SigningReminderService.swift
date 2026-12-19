import Foundation
import UserNotifications

@MainActor
final class SigningReminderService: ObservableObject {
    @Published private(set) var lastResetDate: Date

    private let defaultsKey = "WebAppRuntime.signingResetDate"

    init() {
        if let saved = UserDefaults.standard.object(forKey: defaultsKey) as? Date {
            self.lastResetDate = saved
        } else {
            let now = Date()
            UserDefaults.standard.set(now, forKey: defaultsKey)
            self.lastResetDate = now
        }
    }

    var daysRemaining: Int {
        let elapsed = Calendar.current.dateComponents([.day], from: lastResetDate, to: Date()).day ?? 0
        return max(0, 7 - elapsed)
    }

    func resetSevenDayTimer() {
        let now = Date()
        lastResetDate = now
        UserDefaults.standard.set(now, forKey: defaultsKey)
        scheduleReminders()
    }

    func scheduleRemindersIfNeeded() {
        UNUserNotificationCenter.current().getPendingNotificationRequests { [weak self] requests in
            if requests.isEmpty {
                Task { @MainActor [weak self] in
                    self?.scheduleReminders()
                }
            }
        }
    }

    private func scheduleReminders() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.removePendingNotificationRequests(withIdentifiers: ["signing-day-5", "signing-day-6"])

            let day5 = UNMutableNotificationContent()
            day5.title = "Pengingat Signing WebRuntime"
            day5.body = "Masa aktif WebRuntime tersisa 2 hari. Pastikan SideStore melakukan refresh via Wi-Fi."
            day5.sound = .default

            let day6 = UNMutableNotificationContent()
            day6.title = "Pengingat Signing WebRuntime"
            day6.body = "Masa aktif WebRuntime berakhir besok! Buka SideStore sekarang agar aplikasi tidak terkunci."
            day6.sound = .default

            let trigger5 = UNTimeIntervalNotificationTrigger(timeInterval: 5 * 86400, repeats: false)
            let trigger6 = UNTimeIntervalNotificationTrigger(timeInterval: 6 * 86400, repeats: false)

            center.add(UNNotificationRequest(identifier: "signing-day-5", content: day5, trigger: trigger5))
            center.add(UNNotificationRequest(identifier: "signing-day-6", content: day6, trigger: trigger6))
        }
    }
}
