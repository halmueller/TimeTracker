# TimeTracker

Records when this Mac account is in use: on screen and with the Mac awake. Locked-screen time counts.

    swift build -c release
    .build/release/TimeTracker install

`install` copies the program to `~/.local/bin/TimeTracker` and adds a LaunchAgent for this account only.
Then use `TimeTracker status`, `TimeTracker report [--day|--week] [YYYY-MM-DD]`, or `TimeTracker uninstall`.

Events are in `~/Library/Application Support/TimeTracker/events.csv`. `elapsed_seconds` is the length of
the period (`working` or `away`) that the event ended. After a crash or power loss, the open period is
closed at the last one-minute heartbeat and marked `recovered`.

Set `TIMETRACKER_DIR` to use another data folder when testing with `TimeTracker run`.

## Authors

- Hal Mueller
- Claude Code

## License

MIT. See [LICENSE](LICENSE).
