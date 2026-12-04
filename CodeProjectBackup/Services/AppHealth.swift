import AppKit
import Foundation
import ServiceManagement

/// Launch at login through `SMAppService.mainApp`. The state lives in the system
/// (System Settings › General › Login Items), not in our preferences, so it is read
/// back each time rather than stored.
enum LaunchAtLogin {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static var isEnabled: Bool { status == .enabled }

    /// Shown under the toggle.
    static var statusText: String {
        switch status {
        case .enabled: return "Opens when you log in."
        case .requiresApproval: return "Waiting for approval in System Settings › General › Login Items."
        case .notRegistered: return "Off. If the Mac restarts or the app quits, scheduled backups stop until you open it again."
        case .notFound: return "macOS cannot find this copy of the app. Move it to Applications and turn this on again."
        @unknown default: return "Unknown state."
        }
    }

    /// Returns an error message, or nil on success.
    @discardableResult
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                if status != .enabled { try SMAppService.mainApp.register() }
            } else if status == .enabled || status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
            AppLog.write(enabled ? "Launch at login turned on (status: \(status.label))" : "Launch at login turned off")
            return nil
        } catch {
            AppLog.write("Launch at login change failed: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

extension SMAppService.Status {
    var label: String {
        switch self {
        case .enabled: return "enabled"
        case .requiresApproval: return "requires approval"
        case .notRegistered: return "not registered"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }
}

/// App lifecycle log: launches, quits, refused second copies and skipped scheduled runs.
/// Kept apart from `runs.log` (one line per run) so an unexplained stop leaves evidence:
/// a launch line with no quit line before it means the app was killed or crashed.
enum AppLog {
    static var path: String {
        (RunLogService.logDirectory as NSString).appendingPathComponent("app.log")
    }

    private static let lock = NSLock()
    private static let maxBytes = 512 * 1024

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let fileManager = FileManager.default
        try? fileManager.createDirectory(atPath: RunLogService.logDirectory, withIntermediateDirectories: true)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withTimeZone]
        let line = "\(formatter.string(from: Date())) [\(AppInfo.versionLabel) pid \(getpid())] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        // Keep the newest half when the file grows past the limit.
        if let size = (try? fileManager.attributesOfItem(atPath: path))?[.size] as? Int, size > maxBytes,
           let existing = fileManager.contents(atPath: path) {
            try? existing.suffix(maxBytes / 2).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }
}

enum AppInfo {
    static var versionLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(version) (\(build))"
    }
}

/// One copy only. Two copies both run the schedule, so the same backup would start twice.
/// A second copy can come from a login item plus a manual launch, a watchdog, or a test
/// build started while the installed app is running.
enum SingleInstance {
    /// Returns the other running copy, if there is one.
    static func otherInstance() -> NSRunningApplication? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { $0.processIdentifier != me && !$0.isTerminated }
    }
}

/// Things that would make a scheduled backup fail or never happen, checked before every
/// scheduled run and shown in the menu and in Settings › Schedule.
struct HealthProblem: Equatable {
    enum Severity { case blocksRun, warning }
    var severity: Severity
    var title: String
    var detail: String
}

enum HealthCheck {
    /// The archive's destination folder: the setting itself when it is a folder (or ends in
    /// "/"), otherwise the folder the zip file would be written into.
    static func archiveFolder(for setting: String) -> String {
        let trimmed = setting.trimmingCharacters(in: .whitespaces)
        let expanded = (trimmed.isEmpty ? "~/Downloads" : trimmed).expandingTilde()
        var isDirectory: ObjCBool = false
        if expanded.hasSuffix("/") || (FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory) && isDirectory.boolValue) {
            return expanded
        }
        return (expanded as NSString).deletingLastPathComponent
    }

    /// How long without a successful backup before the menu says it is overdue.
    static func overdueAfter(_ mode: ScheduleMode) -> TimeInterval? {
        switch mode {
        case .manual: return nil
        case .hourly: return 3 * 3600
        case .daily: return 2 * 86400
        case .weekly: return 8 * 86400
        }
    }

    static func problems(settings: SettingsStore, now: Date = Date()) -> [HealthProblem] {
        var problems: [HealthProblem] = []
        let fileManager = FileManager.default

        if !fileManager.fileExists(atPath: settings.resolvedSearchRoot) {
            problems.append(HealthProblem(
                severity: .blocksRun,
                title: "Search folder not found",
                detail: settings.searchRoot))
        }

        if settings.doArchive {
            let folder = archiveFolder(for: settings.zipPath)
            var isDirectory: ObjCBool = false
            if !(fileManager.fileExists(atPath: folder, isDirectory: &isDirectory) && isDirectory.boolValue) {
                problems.append(HealthProblem(
                    severity: .blocksRun,
                    title: "Archive folder not available",
                    detail: "\(folder) is missing. If it is on a network or external drive, connect it."))
            } else if !fileManager.isWritableFile(atPath: folder) {
                problems.append(HealthProblem(
                    severity: .blocksRun,
                    title: "Archive folder is read-only",
                    detail: folder))
            }

            if settings.passwordMode != .none {
                let account = settings.passwordMode == .keychain ? KeychainAccount.zipPassword : KeychainAccount.customPassword
                if !KeychainService.hasPassword(account: account) {
                    problems.append(HealthProblem(
                        severity: .blocksRun,
                        title: "No zip password saved",
                        detail: "\(settings.passwordMode.label) mode has no saved password, so the archive would be skipped. Save one in Settings › Archive."))
                }
            }
        }

        if settings.scheduleMode != .manual {
            if !LaunchAtLogin.isEnabled {
                problems.append(HealthProblem(
                    severity: .warning,
                    title: "Not set to open at login",
                    detail: "Scheduled backups only run while the app is open. Turn on Open at Login in Settings › Schedule."))
            }
            if let limit = overdueAfter(settings.scheduleMode) {
                if let last = settings.lastSuccessfulBackup {
                    let age = now.timeIntervalSince(last)
                    if age > limit {
                        problems.append(HealthProblem(
                            severity: .warning,
                            title: "Backup overdue",
                            detail: "The last successful backup was \(last.formatted(.relative(presentation: .named)))."))
                    }
                }
            }
        }
        return problems
    }
}

/// Holds the current problems for the menu and Settings. Refreshed by the scheduler every
/// minute and whenever the menu or Settings appears, so views never touch the Keychain or
/// the file system while drawing.
@MainActor
final class HealthMonitor: ObservableObject {
    static let shared = HealthMonitor()

    @Published private(set) var problems: [HealthProblem] = []
    @Published private(set) var launchAtLoginEnabled = LaunchAtLogin.isEnabled
    @Published private(set) var launchAtLoginStatusText = LaunchAtLogin.statusText

    func refresh() {
        problems = HealthCheck.problems(settings: .shared)
        launchAtLoginEnabled = LaunchAtLogin.isEnabled
        launchAtLoginStatusText = LaunchAtLogin.statusText
    }

    var blockingProblems: [HealthProblem] { problems.filter { $0.severity == .blocksRun } }
}
