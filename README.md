<p align="center">
  <img src="Assets/AppIcon.png" width="128" height="128" alt="Continuum icon">
</p>

<h1 align="center">Continuum</h1>

<p align="center">
  Closed-lid operation for macOS with battery and thermal protection.
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

Continuum is an open-source native macOS menu bar application for keeping a MacBook running after its lid is closed, with explicit control, continuous monitoring, and fail-safe recovery.

For Apple Silicon MacBooks running macOS 15 or later.

[Download Continuum 0.3.5 for Apple Silicon](https://github.com/eddysaynun/Continuum/releases/download/v0.3.5/Continuum-0.3.5-arm64.dmg) · [SHA-256 file](https://github.com/eddysaynun/Continuum/releases/download/v0.3.5/Continuum-0.3.5-arm64.dmg.sha256) · [Release notes](https://github.com/eddysaynun/Continuum/releases/tag/v0.3.5)

## Highlights

- Native SwiftUI menu bar application with a dedicated details window.
- Keeps monitoring after the window is closed; the privileged helper remains active if the GUI exits.
- Restores normal sleep below the battery reserve (20% by default) or at the configured thermal threshold.
- Fails closed when critical sensors remain unavailable for 15 seconds.
- Optional launch at login and a separate, off-by-default restore-after-reboot policy.
- Narrow, authenticated XPC boundary with no generic shell or command execution.
- Monitoring and sleep protection run locally. Sparkle contacts GitHub on request or when you enable automatic updates. Sensor readings stay on your Mac.
- Builds with Apple Command Line Tools; the full Xcode application is not required.

## Using Continuum

The interface, diagnostics and notifications follow the macOS language preference for Continuum, with support for English and Simplified Chinese.

<p align="center">
  <img src="Assets/Overview-en.png" width="760" alt="Continuum overview with a timed session and automatic sleep limits">
  <br><em>Overview on the main branch with simulated readings</em>
</p>

- In the development build, use `⌘1`, `⌘2`, and `⌘3` for **Overview**, **Trends**, and **History**. Click a reading in the overview or menu bar popover to open its chart. Click the chart to pin a reading, step through samples with `←` and `→`, and press `Esc` to return to the latest reading.
- Set the duration before starting Keep Awake in the overview or menu bar. The default is unlimited. Pick a preset or enter 1–480 minutes. Extend a running timer by 30 minutes at a time, up to 8 hours total. Extensions apply to that session only.
- For a one-off timer, right-click the menu bar icon or use **Quick timer** in the popover. Choose 15 or 30 minutes, or 1 or 2 hours. This keeps the saved duration and uses the same AC and safety rules.
- When a session is active, choose **Stop and Quit** or **Quit App Only** from the quit dialog (also available with `⌘Q`). The first waits for sleep verification. The second leaves the session and protection running without notifications.
- **Require external power** is off by default. When enabled, the helper requires external power to start. It ends the session on the next check if power is disconnected or cannot be verified. Reconnecting power leaves Keep Awake off.
- Adjust the battery reserve from 20% to 80% in 5% increments in the overview or Settings. If a new battery or thermal threshold would immediately stop an active session, the app asks for confirmation first.
- Select a temperature, fan speed, or battery reading to inspect the last 15 minutes or hour. Hover to see individual readings. Gaps indicate missing data. Export the selected interval as a CSV with UTC timestamps, temperatures (°C), fan speeds (RPM), and battery percentages. The app keeps trends in memory until you clear them or quit. Clearing trends leaves the shared event history intact.
- **History** shows the last 20 starts, stops and protection events on this Mac, including readings and measured session durations when available. This history is shared across local users. Acknowledge any pending safety event before clearing it.
- Open Settings with `⌘,` to show an icon, temperature or remaining time in the menu bar. Optional alerts for automatic stops and safety events request permission only when enabled. Once notifications are enabled, you can opt in to a reminder when a timer crosses five minutes remaining. Extending past five minutes lets it remind you again. Alerts require the app to be running. The helper continues recording events after the app quits.

The helper checks active sessions roughly every three seconds. When only the menu bar is visible and no session or warning is active, the app refreshes every six seconds. Showing a live temperature keeps three-second updates. When the app quits with no running session or pending recovery, the helper stops periodic sampling. Timers survive closing just the UI and restarting the helper. They end when the Mac reboots. Stopping manually preserves an existing sleep prohibition unless another tool has already removed it. Expiration, AC-only stops and safety events allow normal sleep. If recovery fails, the helper retries and requires verification before accepting acknowledgment.

Choose **Open Details** and open **Diagnostics** from the toolbar (the **…** menu in 0.3.5) to recheck the helper, system sleep setting and sensor availability. If sleep remains blocked after you stop Keep Awake, check other power utilities and select **Recheck**. **Copy Diagnostics** copies only versions and status to the clipboard. It does not upload the report.

## Protection defaults

| Protection | Default behavior |
| --- | --- |
| Battery | Restore normal sleep below 20% |
| Temperature | Restore normal sleep at 85°C |
| Thermal range | User-adjustable from 75–90°C |
| Sensor failure | Restore normal sleep after 15 seconds without critical readings |
| Safety recovery | Latch the event; acknowledgement is required before re-enabling |
| Reboot policy | Do not restore Keep Awake unless explicitly enabled |
| Fan control | Keep macOS automatic control unless a safe hardware capability is verified |

Safety recovery returns macOS to its normal sleep behavior without forcing an actively used Mac to sleep immediately.

## Menu bar operation

Continuum is designed to remain available from the macOS menu bar:

- Opening Continuum shows the main window. Closing it leaves the menu bar item running. Open the app again to bring the window back.
- **Launch at login** starts Continuum in the menu bar without opening the main window.
- Quitting only the app removes the menu bar item. The helper continues protecting active sessions.
- Restoring unlimited sessions after reboot is independent of launch at login and disabled by default.

## Software updates

Choose **Open Details → … → Check for Updates** to check now. With **Automatic updates** enabled, Continuum checks about every 24 hours while running and downloads updates for the app and helper together. **Release notes** shows the current version and opens GitHub Releases.

## Architecture

| Component | Responsibility | Privilege |
| --- | --- | --- |
| `Continuum.app` | Menu bar UI, details window, user settings | Current user |
| `ContinuumHelper` | Sensor monitoring and fail-safe system control | Privileged background service |
| `ContinuumCore` | Shared models and safety state machine | Shared library code |
| `CHIDSensors` | Local IOKit temperature and power readings | In-process native bridge |

Privileged operations are isolated from the GUI behind a narrow, authenticated interface. Continuum does not expose generic command execution.

## Hardware and fan support

Battery data comes from IOKit power-source APIs. Temperature data comes from the local IOKit HID event system because the tested M5 does not expose the older `powermetrics smc` sampler.

Manual fan control is intentionally unavailable. Continuum reads the current fan speed and retries failed connections after 30 seconds. It leaves fan management to macOS and never writes SMC fan values. The read-only key handling follows the approach used by [Stats](https://github.com/exelban/stats/blob/master/SMC/smc.swift).

## Development

```sh
make test    # check the safety state machine and isolated app/helper integration
make ui-previews  # render sample windows in build/ui-review without installing
make probe   # read temperature, battery, sleep status, and current fan RPM
make build   # create and verify the signed release app bundle
make dmg           # build a local PKG, DMG, and disk image checksum
make test-updates  # check and download in isolation without installing
```

[Updates and releases](docs/updates.md) · [Contributing](CONTRIBUTING.md) · [Reporting issues](SECURITY.md)

## License

Continuum is available under the [MIT License](LICENSE).
