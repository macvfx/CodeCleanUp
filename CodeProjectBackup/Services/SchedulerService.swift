import Foundation

@MainActor
final class SchedulerService: ObservableObject {
    static let shared = SchedulerService()

    private let settings = SettingsStore.shared
    private let runManager = RunManager.shared
    private var timer: Timer?
    /// After a scheduled run is held back by a problem, wait this long before checking again.
    private let blockedRetryInterval: TimeInterval = 15 * 60
    private var blockedUntil: Date?
    private var lastBlockedReason: String?

    func start() {
        stop()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkDue()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkDue()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func checkDue() {
        HealthMonitor.shared.refresh()
        guard !runManager.isRunning else { return }
        if let blockedUntil, Date() < blockedUntil { return }
        switch settings.scheduleMode {
        case .manual:
            return
        case .hourly:
            if let last = settings.lastScheduledRun {
                guard Date().timeIntervalSince(last) >= 3600 else { return }
            }
            trigger()
        case .daily, .weekly:
            guard let slot = mostRecentSlot() else { return }
            if let last = settings.lastScheduledRun, last >= slot { return }
            if Date() >= slot {
                trigger()
            }
        }
    }

    private func mostRecentSlot() -> Date? {
        let calendar = Calendar.current
        var components = DateComponents()
        components.hour = settings.scheduleHour
        components.minute = settings.scheduleMinute
        switch settings.scheduleMode {
        case .daily:
            break
        case .weekly:
            components.weekday = settings.scheduleWeekday
        default:
            return nil
        }
        return calendar.nextDate(
            after: Date(),
            matching: components,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .backward
        )
    }

    private func trigger() {
        // Check first: a run that cannot work (search folder gone, archive drive not
        // connected, no saved password) is held back and retried every 15 minutes, rather
        // than marked done for this slot. Each new reason is logged once.
        let blocking = HealthMonitor.shared.blockingProblems
        if let first = blocking.first {
            let reason = blocking.map { "\($0.title): \($0.detail)" }.joined(separator: "; ")
            if reason != lastBlockedReason {
                AppLog.write("Scheduled backup held back, retrying every 15 minutes. \(reason)")
                RunLogService.record(start: Date(), end: Date(), status: "SKIPPED", mode: settings.scheduleMode.rawValue,
                                     details: "Scheduled backup held back: \(first.title)")
                lastBlockedReason = reason
            }
            blockedUntil = Date().addingTimeInterval(blockedRetryInterval)
            return
        }
        if lastBlockedReason != nil {
            AppLog.write("Scheduled backup no longer held back; running now.")
        }
        lastBlockedReason = nil
        blockedUntil = nil
        settings.lastScheduledRun = Date()
        let config = settings.makeRunConfiguration()
        runManager.run(config: config)
    }
}
