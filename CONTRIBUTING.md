# Contributing

Contributions are welcome, especially hardware validation and safety fixes.

1. Install Apple Command Line Tools.
2. Run `make test` and `make build` before opening a pull request.
3. Keep privileged operations fixed and typed. Never add a generic shell or raw-command API.
4. Do not claim temperature or fan support without readback evidence from the named Mac model and macOS version.
5. Keep build and automated tests read-only with respect to live sleep and fan state.

For manual fan support, a contribution must verify hardware minimum/maximum RPM, bounded write, readback, and restoration to automatic mode on every failure path. GPL code must not be copied or linked into this MIT project.

## Local checks

- `make test` checks the safety state machine, login items in a temporary directory, service recovery, timers, notification handling, trends and update deferral. Keep both `Resources/*.lproj/Localizable.strings` tables in sync, including the order of format arguments. Two clients connect to an anonymous XPC listener using the real client transport and helper runtime with simulated hardware. A timer expires while the client is disconnected. Additional checks cover simultaneous commands, a deterministic 4,096-step fault sequence and bounded subprocess output with local test commands. The test does not connect to the installed service or invoke an installer.
- `make ui-previews` renders the native SwiftUI views with fixture readings in offscreen windows. Inspect `build/ui-review/` (Simplified Chinese) and `build/ui-review/en/` (English) for light, dark, minimum-size and recovery states. Language overrides apply to the test process only. CI runs this check before building the app. It rejects blank renders, checks both halves of Settings, and exercises the native status menu against a test channel. It does not start the installed app or request notification permission. For a local comparison, `CONTINUUM_PROFILE=1 make ui-previews` repeats the full-hour render five times. Timings include PNG encoding and writing, so compare runs on the same machine.
- `python3 -B scripts/test_release.py` checks release metadata and publication safeguards without publishing anything.

The isolated checks do not exercise launchd registration, code-signing admission, interactive permissions, hardware writes, or an actual OS sleep transition. Use a dedicated test Mac when verifying those paths.
