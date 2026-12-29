<p align="center">
  <img src="Assets/AppIcon.png" width="128" height="128" alt="Continuum icon">
</p>

<h1 align="center">Continuum</h1>

<p align="center">
  Safe closed-lid operation for macOS, with battery and thermal protection.
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

Continuum is an open-source native macOS menu bar application for keeping a MacBook running after its lid is closed, with explicit control, continuous monitoring, and fail-safe recovery.

> [!IMPORTANT]
> Closed-lid operation can increase power consumption and heat. Continuum reduces risk but cannot override hardware limits or macOS firmware protection. Keep the Mac ventilated and use this feature deliberately.

## Highlights

- Native SwiftUI menu bar application with a dedicated details window.
- Keeps monitoring after the window is closed; the privileged helper remains active if the GUI exits.
- Restores normal sleep below the battery reserve (20% by default) or at the configured thermal threshold.
- Fails closed when critical sensors remain unavailable for 15 seconds.
- Optional launch at login and a separate, off-by-default restore-after-reboot policy.
- Narrow, authenticated XPC boundary with no generic shell or command execution.
- Monitoring and sleep protection run locally. Sparkle contacts GitHub on request or when you enable automatic updates. Sensor readings stay on your Mac.
- Builds with Apple Command Line Tools; the full Xcode application is not required.

## In development

These changes are in the source tree and are absent from the 0.3.4 installer. Use a matching app and helper.

The app follows the macOS language preference for Continuum. English and Simplified Chinese are available for the interface, diagnostics and notifications.

<p align="center">
  <img src="Assets/Overview-en.png" width="760" alt="Continuum overview with a timed session and automatic sleep limits">
  <br><em>Development build with simulated readings</em>
</p>

- Set the duration before starting Keep Awake in the overview or menu bar. The default is unlimited. Pick a preset or enter 1–480 minutes. Extend a running timer by 30 minutes at a time, up to 8 hours total. Extensions apply to that session only.
- For a one-off timer, right-click the menu bar icon or use **Quick timer** in the popover. Choose 15 or 30 minutes, or 1 or 2 hours. This keeps the saved duration and uses the same AC and safety rules.
- When a session is active, choose **Stop and Quit** or **Quit App Only** from the quit dialog (also available with `⌘Q`). The first waits for sleep verification. The second leaves the session and protection running without notifications.
- **Require external power** is off by default. When enabled, the helper requires external power to start. It ends the session on the next check if power is disconnected or cannot be verified. Reconnecting power leaves Keep Awake off.
- Adjust the battery reserve from 20% to 80% in 5% increments in the overview or Settings. If a new battery or thermal threshold would immediately stop an active session, the app asks for confirmation first.
- Select a temperature, fan speed, or battery reading to inspect the last 15 minutes or hour. Hover to see individual readings. Gaps indicate missing data. Export the selected interval as a CSV with UTC timestamps, temperatures (°C), fan speeds (RPM), and battery percentages. The app keeps trends in memory until you clear them or quit. Clearing trends leaves the shared event history intact.
- **History** shows the last 20 starts, stops and protection events on this Mac, including readings and measured session durations when available. This history is shared across local users. Acknowledge any pending safety event before clearing it.
- Open Settings with `⌘,` to show an icon, temperature or remaining time in the menu bar. Optional alerts for automatic stops and safety events request permission only when enabled. Once notifications are enabled, you can opt in to a reminder when a timer crosses five minutes remaining. Extending past five minutes lets it remind you again. Alerts require the app to be running. The helper continues recording events after the app quits.

The helper checks active sessions roughly every three seconds. When only the menu bar is visible and no session or warning is active, the app refreshes every six seconds. Showing a live temperature keeps three-second updates. When the app quits with no running session or pending recovery, the helper stops periodic sampling. Timers survive closing just the UI and restarting the helper. They end when the Mac reboots. Stopping manually preserves an existing sleep prohibition unless another tool has already removed it. Expiration, AC-only stops and safety events allow normal sleep. If recovery fails, the helper retries and requires verification before accepting acknowledgment.

Choose **Open Details → … → Diagnostics** to recheck the helper, system sleep setting and sensor availability. If sleep remains blocked after you stop Keep Awake, check other power utilities and select **Recheck**. **Copy Diagnostics** copies only versions and status to the clipboard. It does not upload the report.

## Safety defaults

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

## Install

Continuum runs on Apple Silicon MacBooks with macOS 15 or later. Hardware testing primarily uses an M5. Installation requires administrator approval to install `/Applications/Continuum.app` and register the system service that monitors power and temperature and manages sleep.

### Install from a DMG

[Download Continuum 0.3.4 for Apple Silicon](https://github.com/eddysaynun/Continuum/releases/download/v0.3.4/Continuum-0.3.4-arm64.dmg) · [SHA-256 file](https://github.com/eddysaynun/Continuum/releases/download/v0.3.4/Continuum-0.3.4-arm64.dmg.sha256) · [Release notes](https://github.com/eddysaynun/Continuum/releases/tag/v0.3.4)

> [!WARNING]
> The installer has no Developer ID signature or Apple notarization. It requires administrator approval to register a privileged service. A checksum verifies file consistency only. Proceed only if you trust the source and understand the risk.

1. Download both files above. In the download directory, run `shasum -a 256 -c Continuum-0.3.4-arm64.dmg.sha256` and check for `OK`.
2. Keep the lid open. Open the DMG, double-click the PKG, and authorize the macOS Installer. For upgrades, turn off Keep Awake first and leave the previous version installed.
3. If macOS cannot verify the developer, confirm the source. Only if you trust the file and are sure it is intact, follow [Apple’s guidance](https://support.apple.com/en-us/102445) to select **System Settings → Privacy & Security → Open Anyway** for this installer. Keep Gatekeeper enabled. Stop if verification fails or macOS warns about malware or damage.
4. Open Continuum from Applications. Check that the main window shows “已就绪” (Ready) and valid sensor readings before enabling Keep Awake. Press `⌘,` to open Settings.

### Install from source

The first build needs internet access to fetch the pinned Sparkle 2 dependency. Install Apple Command Line Tools if needed. Wait for installation to finish before continuing.

```sh
xcode-select --install
```

```sh
git clone https://github.com/eddysaynun/Continuum.git
cd Continuum
make test
make install
```

Enter your administrator password when prompted. Continuum opens its main window and adds a menu bar icon. Keep the clone for updates and removal. Running `make build` alone lets you preview the interface without installing the helper.

## Update the app and helper

Choose **Open Details → … → Check for Updates** (打开详情 → … → 检查更新 in 0.3.4) to check manually. Enable **Automatic updates** (自动更新) to let Sparkle check about every 24 hours while the app runs and download eligible updates in the background. This is off by default. If you previously enabled checks only, opt in again to allow downloads. **Release notes** (版本记录) shows the current version and opens GitHub Releases.

Manual checks ask before downloading the complete PKG. Sparkle verifies the signed feed and package. macOS still requires administrator authorization for installation. Keep Awake delays updates. Version 0.3.4 (build 14) is the first release available through the Sparkle feed. If your version does not include Sparkle, install the DMG once to enable in-app updates.

Keep the lid open, turn off Keep Awake, and finish tasks that require uninterrupted operation. Updating restores normal sleep. **Skip uninstallation** to preserve your settings.

- **Source installs** — Run `make update` in a clean clone. It fast-forwards the current branch, runs the self-check, reinstalls both components, and opens the app.
- **DMG installs** — Follow the DMG steps above with the newer package. The installer closes the old app and updates both components in place, preserving the thermal limit, reboot policy, and login item. Replacing the app alone can break helper authentication.

Confirm the service is ready before enabling Keep Awake again. If an update fails or the service stays disconnected, keep the lid open and rerun the trusted full installer or `make install` from source. See [recovery instructions](SECURITY.md#operational-recovery) if normal sleep does not return.

## Uninstall and recovery

Run `make uninstall` from the source directory. If necessary, clone the repository and enter the directory first. Removal restores normal sleep and deletes the app, helper, system state, and current user's login item. Moving the app to the Trash leaves the helper installed.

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

Automated build and test targets do not change the live sleep or fan state. Do not run the helper executable directly without a probe flag; launchd owns its installed lifecycle.

### macOS installer

Run `make dmg` on Apple Silicon. The `*-local.dmg` is for local testing only. Its installer lacks a Developer ID signature and Apple notarization, so macOS may block it. Keep these test builds off GitHub Releases.

Public distribution builds run in the [GitHub Actions release workflow](docs/updates.md#github-release-流水线). To test notarization separately, configure the Developer ID Application and Developer ID Installer certificates and private keys in Keychain, along with a `notarytool` credentials profile. Export the full certificate names as `APP_SIGN_IDENTITY` and `INSTALLER_SIGN_IDENTITY`, and the profile name as `NOTARY_PROFILE`. Run `make release-dmg` to sign the PKG and DMG, submit both to Apple for notarization, staple the tickets, and check Gatekeeper acceptance. This command does not publish to GitHub.

## Project status

Continuum is available as source and an unnotarized DMG. Hardware validation is ongoing. See the [update test and release guide](docs/updates.md). The current release does not include notarized downloads, long-term sensor archives, custom fan curves, Intel Mac validation, or App Store distribution.

Security issues should be reported according to [SECURITY.md](SECURITY.md). Contributions are described in [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Continuum is available under the [MIT License](LICENSE).
