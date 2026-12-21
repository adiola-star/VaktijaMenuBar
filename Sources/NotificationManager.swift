import AppKit
import Foundation
import UserNotifications

/// Upravlja macOS sistemskim notifikacijama putem `UNUserNotificationCenter`
/// uz izbor zvuka (sistemski, blagi ton, zvono, tihi režim) i strogu zaštitu od dupliranja alarma.
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private let cacheManager: CacheManager
    private let hasAppBundle: Bool
    private var lastScheduledAlarms: [PrayerAlarm] = []
    private var lastScheduledLanguage: AppLanguage = .bs

    /// Da li su sistemske notifikacije odobrene od strane korisnika (za prikaz statusa).
    private(set) var isAuthorized: Bool = true

    init(cacheManager: CacheManager) {
        self.cacheManager = cacheManager
        self.hasAppBundle = Bundle.main.bundleIdentifier != nil
        super.init()

        if hasAppBundle {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            requestAuthorization()
        }
    }

    func requestAuthorization() {
        guard hasAppBundle else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            self?.isAuthorized = granted
            if let error = error {
                NSLog("[VaktijaMenuBar] Greška pri traženju dozvole za notifikacije: %@", error.localizedDescription)
            }
        }
    }

    /// Uklanja sve zakazane (neposlane) Vaktija alarme.
    func clearAllScheduledAlarms() {
        lastScheduledAlarms = []
        guard hasAppBundle else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ids = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("vaktija-") }
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
    }

    /// Zakazuje listu budućih alarma (alarmi isteka + podsjetnici prije nastupa vakta).
    /// Alarm koji je već okinut (`hasAlarmFired`) nikada se neće ponovo zakazati.
    func scheduleAlarms(
        _ alarms: [PrayerAlarm],
        language: AppLanguage,
        calendar: Calendar = .current
    ) {
        let anyEnabled = cacheManager.notificationsEnabled || cacheManager.prePrayerReminder != .off
        guard anyEnabled else {
            clearAllScheduledAlarms()
            return
        }

        let now = Date()
        let eligible = alarms.filter { alarm in
            alarm.triggerDate > now && !cacheManager.hasAlarmFired(id: alarm.id)
        }
        lastScheduledAlarms = eligible
        lastScheduledLanguage = language

        guard hasAppBundle else { return }

        let soundOption = cacheManager.notificationSound
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { [weak self] existing in
            guard let self = self else { return }
            let oldIds = existing
                .map(\.identifier)
                .filter { $0.hasPrefix("vaktija-") }
            if !oldIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: oldIds)
            }

            for alarm in eligible {
                let content = UNMutableNotificationContent()
                content.title = alarm.notificationTitle(in: language)
                content.body = alarm.notificationBody(in: language)
                content.sound = self.resolvedNotificationSound(for: soundOption)
                if #available(macOS 12.0, *) {
                    content.interruptionLevel = (soundOption == .silent) ? .passive : .timeSensitive
                }

                let components = calendar.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second],
                    from: alarm.triggerDate
                )
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let request = UNNotificationRequest(
                    identifier: alarm.id,
                    content: content,
                    trigger: trigger
                )

                center.add(request) { error in
                    if let error = error {
                        NSLog("[VaktijaMenuBar] Neuspješno zakazivanje alarma %@: %@", alarm.id, error.localizedDescription)
                    }
                }
            }
        }
    }

    /// Poziva se periodično (na svakom ticku tajmera):
    /// 1) Bilježi prošle alarme kao poslane (sprječava naknadno dupliranje).
    /// 2) Ako se aplikacija pokreće bez .app bundle-a (razvojni režim), šalje fallback obavijest.
    func checkAndMarkPassedAlarms(now: Date = Date()) {
        let anyEnabled = cacheManager.notificationsEnabled || cacheManager.prePrayerReminder != .off
        guard anyEnabled else { return }

        for alarm in lastScheduledAlarms {
            guard !cacheManager.hasAlarmFired(id: alarm.id) else { continue }
            let elapsed = now.timeIntervalSince(alarm.triggerDate)
            if elapsed >= 0 {
                cacheManager.markAlarmFired(id: alarm.id, at: now)
                if !hasAppBundle && elapsed < 90 {
                    sendFallbackNotification(
                        title: alarm.notificationTitle(in: lastScheduledLanguage),
                        body: alarm.notificationBody(in: lastScheduledLanguage),
                        soundOption: cacheManager.notificationSound
                    )
                }
            }
        }
    }

    /// Šalje testnu obavijest koristeći trenutno odabrani zvuk (ili tihi režim).
    func sendTestNotification(cityName: String, language: AppLanguage) {
        let title = LocalizationManager.testNotificationTitle(in: language)
        let soundOption = cacheManager.notificationSound
        let soundName = LocalizationManager.notificationSoundLabel(soundOption, in: language)
        let body = "\(LocalizationManager.testNotificationBody(cityName: cityName, in: language)) (\(soundName))"

        guard hasAppBundle else {
            sendFallbackNotification(title: title, body: body, soundOption: soundOption)
            return
        }

        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = resolvedNotificationSound(for: soundOption)
        if #available(macOS 12.0, *) {
            content.interruptionLevel = (soundOption == .silent) ? .passive : .timeSensitive
        }

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "vaktija-test-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request) { error in
            if let error = error {
                NSLog("[VaktijaMenuBar] Testna notifikacija nije uspjela: %@", error.localizedDescription)
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let id = notification.request.identifier
        if id.hasPrefix("vaktija-") && !id.hasPrefix("vaktija-test-") {
            cacheManager.markAlarmFired(id: id)
        }
        let isSilent = (cacheManager.notificationSound == .silent)
        if #available(macOS 11.0, *) {
            completionHandler(isSilent ? [.banner, .list] : [.banner, .sound, .list])
        } else {
            completionHandler(isSilent ? [.alert] : [.alert, .sound])
        }
    }

    // MARK: - Pomoćne metode za zvuk

    private func resolvedNotificationSound(for option: NotificationSoundOption) -> UNNotificationSound? {
        switch option {
        case .system:
            return UNNotificationSound.default
        case .gentle:
            return UNNotificationSound(named: UNNotificationSoundName("Tink.aiff"))
        case .chime:
            return UNNotificationSound(named: UNNotificationSoundName("Glass.aiff"))
        case .silent:
            return nil
        }
    }

    private func sendFallbackNotification(title: String, body: String, soundOption: NotificationSoundOption) {
        let escapedTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedBody = body.replacingOccurrences(of: "\"", with: "\\\"")
        let soundClause: String
        switch soundOption {
        case .system, .chime:
            soundClause = " sound name \"Glass\""
        case .gentle:
            soundClause = " sound name \"Tink\""
        case .silent:
            soundClause = ""
        }
        let script = "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\"\(soundClause)"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }
}
