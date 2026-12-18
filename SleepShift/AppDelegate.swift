//
//  AppDelegate.swift
//  SleepShift
//
//  Created by Edward Prokopik on 10/28/25.
//

import UIKit
import SwiftData
import BackgroundTasks
import UserNotifications

@main
class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    static let bgTaskID = "com.prokopik.sleepshift.refresh"

    let modelContainer: ModelContainer = {
        try! ModelContainer(for: ShiftProgram.self, WakeAttempt.self)
    }()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        WakeCheck.registerCategory()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: AppDelegate.bgTaskID, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            Task {
                await SleepShiftManager.shared.refresh()
                refreshTask.setTaskCompleted(success: true)
            }
            AppDelegate.scheduleBackgroundRefresh()
            refreshTask.expirationHandler = { refreshTask.setTaskCompleted(success: false) }
        }
        return true
    }

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: bgTaskID)
        // iOS schedules at its discretion; earliest wakeup is ~1 hour from now
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Notifications

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if info["action"] as? String == "stillUp", let raw = info["morningID"] as? String, let id = UUID(uuidString: raw) {
            switch response.actionIdentifier {
            case WakeCheck.confirmAction:
                WakeCheck.confirm(morningID: id)
            case UNNotificationDefaultActionIdentifier:
                // Opening the notification proves you're up too; go straight to the check-in.
                WakeCheck.confirm(morningID: id)
                await SleepShiftManager.shared.refresh()
                SleepShiftManager.shared.checkInRequested = true
            default: break
            }
            return
        }
        if info["action"] as? String == "checkIn" {
            await SleepShiftManager.shared.refresh()
            SleepShiftManager.shared.checkInRequested = true
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {}
}

