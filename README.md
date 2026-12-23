# TimeTracker

TimeTracker is a simple utility to track the time you spend in particular macOS accounts, handy if you
need to track project time.

It records when an account is in use: on screen and with the Mac awake. Locked-screen time counts.

## Requirements

- To run: macOS 13 or later
- To build: Xcode 15 or later (Swift 5.9)
- To run the tests: Xcode 16 or later

Developed and tested only on macOS 27.3 (Apple silicon) with Swift 6.4; older versions are untested.

## Install and use

    swift build -c release
    .build/release/TimeTracker install

`install` copies the program to `~/.local/bin/TimeTracker` and adds a LaunchAgent for this account only.
Then use `TimeTracker status`, `TimeTracker report [--day|--week] [YYYY-MM-DD]`, or `TimeTracker uninstall`.
Times are shown in hours, rounded to the nearest tenth. Totals are added up before rounding.

Events are in `~/Library/Application Support/TimeTracker/events.csv`. `elapsed_seconds` is the length of
the period (`working` or `away`) that the event ended.

Set `TIMETRACKER_DIR` to use another data folder when testing with `TimeTracker run`.

## Edge cases

- **Locked screen:** counts as work, including time at the lock screen after opening the lid.
- **Sleep:** any sleep stops the timer. Closing the lid is logged as `sleep_lid`, other sleep as `sleep`.
- **Lid closed with an external display:** the timer keeps running if the Mac stays awake.
- **Crash or power loss:** the open period is closed at the last one-minute heartbeat and marked
  `recovered`, so about a minute is lost at most.
- **Cancelled logout:** the timer stops only when macOS actually ends the tracker, not when logout is requested.
- **Background wakes (Power Nap):** not counted as work.
- **System clock changed while working:** a `clock_change` row splits the period so the total stays right.
- **Work past midnight:** reports split it between the two days.

Not yet confirmed in real use: idle sleep, an external display with the lid closed, power loss, a cancelled
logout, background wakes, and clock changes.

## Authors

- Hal Mueller
- Claude Code

## License

MIT. See [LICENSE](LICENSE).
