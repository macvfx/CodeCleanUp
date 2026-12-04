# Code Project Backup and App Watchdog

**Why this app keeps reopening after you quit it:** on the developer's Mac it is listed in
App Watchdog (public repo `macvfx/AppWatchdog`). App Watchdog is a per-user LaunchAgent
that checks every 5 minutes, and reopens Code Project Backup from `/Applications/CodeProjectBackup.app` if it isn't running.
It was added after a backup app quit unnoticed and missed nine days of scheduled backups.

It also reads the app's `lastSuccessfulBackup` preference (written when a scheduled or
manual backup finishes without an error, since 1.3.0) and posts "Backup overdue" when
it's older than its limit.

## Quitting it on purpose (testing a new build)

Pause the watchdog for this app **before** you quit it, and resume it once you're done:

```bash
W="$HOME/Library/Application Support/AppWatchdog/app-watchdog.sh"
"$W" pause com.local.CodeProjectBackup     # 1. stop reopening it, and stop overdue alerts for it
#                       2. quit the installed app, run and test the new build, quit it
"$W" resume com.local.CodeProjectBackup    # 3. the installed copy is reopened within 5 minutes
"$W" status          # check what's running and what's paused
```

`"$W" pause all` pauses every watched app at once.

- **If you forget to pause:** the installed copy comes back within 5 minutes. A copy of
  the app running from anywhere else, such as Xcode or DerivedData, counts as running, so
  the watchdog won't start a second one alongside a test build.
- **After installing a new version** to `/Applications`, nothing needs to change. The
  watchdog reopens whatever is at that path.
- Since 1.3.0, a second copy of the app quits itself at launch. A test build started
  while the installed copy is running exits straight away, and says so in
  `~/Library/Logs/CodeProjectBackup/app.log`. Quit the installed copy first, as below.

## Where the watchdog lives on this Mac

| What | Where |
|---|---|
| Checks (private, never in a repo) | `~/Library/Application Support/AppWatchdog/watchdog.conf` |
| Notes for this Mac's setup | `~/Library/Application Support/AppWatchdog/README.md` |
| Log: reopens, overdue alerts | `~/Library/Logs/AppWatchdog.log` |
| Source, installer | `All Code Projects/App Watchdog/` |

If the bundle ID, app name or install path changes, update `watchdog.conf` too.
