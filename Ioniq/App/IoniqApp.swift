import SwiftUI
import UserNotifications

/// Handles the "Lock" button on the unlocked-car notification.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == UnlockReminder.lockAction {
            try? await CarActions.send(.lock, as: .lock, watchFor: 25)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@main
struct IoniqApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = VehicleStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if store.isSignedIn {
                    RootView()
                } else if store.isRestoring {
                    // Saved login: show a quiet splash instead of flashing the login form.
                    ZStack {
                        Theme.background.ignoresSafeArea()
                        Text("IONIQ 5").font(.system(size: 18, weight: .semibold)).tracking(0.2)
                            .foregroundStyle(Color(white: 0.5))
                    }
                } else {
                    LoginView()
                }
            }
            .environment(store)
            .preferredColorScheme(.dark)
            .tint(Theme.accent)
            .task {
                await store.restoreSession()
                if store.isSignedIn && store.settings.unlockReminderMinutes > 0 { UnlockReminder.requestPermission() }
            }
            .onChange(of: scenePhase) { _, phase in
                // Coming back to the app re-reads Hyundai's *cached* status. Never wakes the car.
                if phase == .active {
                    store.syncCommandFromWidgets()
                    Task { await store.refreshCached() }
                }
                if phase == .background { BackgroundRefresh.schedule() }
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.id)) {
            await BackgroundRefresh.run()
        }
    }
}
