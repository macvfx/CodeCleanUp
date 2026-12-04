# Code Project Backup 1.3.0 (build 10) — Beta

Scheduled backups only run while the app is open, and the app had no way to start itself or to say when a scheduled run could not work. This release makes sure it runs, and that a scheduled backup that can't run says why instead of being skipped quietly.

## New

- **Open at Login** toggle in Settings › Schedule. It shows when macOS is waiting for your approval and opens Login Items settings for you.
- **Checks before each scheduled backup**, listed in Settings › Schedule and shown in the menu:
  - **These hold the run back:** a missing search folder, an archive folder that is missing or read-only (for example a network or external drive that isn't connected), or no saved password for the chosen password mode. The run is tried again every 15 minutes and goes ahead as soon as the problem clears. Before, the scheduled slot was used up even though the run could not work, so the backup was lost until the next one was due.
  - **These are warnings:** a schedule is set but the app doesn't open at login, or the last successful backup is overdue (3 hours for hourly, 2 days for daily, 8 days for weekly).
- **The last successful backup is remembered** across launches. Before, the menu said "No runs yet" after every relaunch.
- **Only one copy runs.** A second copy quits as soon as it starts, so a scheduled backup can't run twice.
- **App log** at `~/Library/Logs/CodeProjectBackup/app.log`: launches, quits, refused second copies and held-back runs. If the previous session ended without a normal quit, the next launch says so.

## Validation

- Release build tested: a second copy quits and names the copy already running; launches and normal quits are logged.
- Universal (arm64 + x86_64) DMG: Developer ID signed, Apple-notarized, stapled, and Gatekeeper-accepted.
- **Not yet tried:** a held-back scheduled run on a real disconnected drive, and the new Settings and menu screens by eye.

Not sandboxed. Zip's built-in encryption is weak: keep the archive on trusted storage. macOS 14 or later.
