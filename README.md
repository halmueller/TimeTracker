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
the period (`working` or `away`) that the event ended. After a crash or power loss, the open period is
closed at the last one-minute heartbeat and marked `recovered`. If the system clock is changed while
working, a `clock_change` row splits the period so the total stays right.

Set `TIMETRACKER_DIR` to use another data folder when testing with `TimeTracker run`.

## Authors

- Hal Mueller
- Claude Code

## License

MIT. See [LICENSE](LICENSE).
