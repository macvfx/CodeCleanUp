import GitHubUpdateChecker
import SwiftUI

@main
struct CodeProjectBackupApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarMenu(
                settings: .shared,
                runManager: .shared,
                onCheckForUpdates: { appDelegate.updater.checkNow() }
            )
        } label: {
            StatusIconView(runManager: .shared)
        }
        .menuBarExtraStyle(.window)
    }
}

struct StatusIconView: View {
    @ObservedObject var runManager: RunManager

    var body: some View {
        Label(
            "Code Project Backup",
            systemImage: runManager.isRunning ? "arrow.triangle.2.circlepath" : "terminal"
        )
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let updater = UpdateCheckerViewModel()
    static weak var current: AppDelegate?

    override init() {
        super.init()
        AppDelegate.current = self
    }

    private static let cleanQuitKey = "lastSessionQuitCleanly"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One copy only: two copies would both run the schedule.
        if let other = SingleInstance.otherInstance() {
            let where_ = other.bundleURL?.path ?? "unknown path"
            AppLog.write("Another copy is already running (pid \(other.processIdentifier), \(where_)); this copy at \(Bundle.main.bundlePath) is quitting.")
            exit(0)
        }

        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.cleanQuitKey) != nil, !defaults.bool(forKey: Self.cleanQuitKey) {
            AppLog.write("The previous session did not quit normally (crash, force quit or kill).")
        }
        defaults.set(false, forKey: Self.cleanQuitKey)
        AppLog.write("Launched from \(Bundle.main.bundlePath); open at login: \(LaunchAtLogin.status.label); schedule: \(SettingsStore.shared.scheduleMode.rawValue)")

        SchedulerService.shared.start()
        updater.checkOnLaunch()
        if CommandLine.arguments.contains("--open-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                SettingsWindowController.shared.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppLog.write("Quit normally")
        UserDefaults.standard.set(true, forKey: Self.cleanQuitKey)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
