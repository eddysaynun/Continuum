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
- Restores normal sleep below 20% battery or at the configured thermal threshold.
- Fails closed when critical sensors remain unavailable for 15 seconds.
- Optional launch at login and a separate, off-by-default restore-after-reboot policy.
- Narrow, authenticated XPC boundary with no generic shell or command execution.
- Monitoring and sleep protection run locally. Sparkle contacts GitHub on request or when you opt into daily checks. Sensor readings stay on your Mac.
- Builds with Apple Command Line Tools; the full Xcode application is not required.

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

- Closing the details window leaves the menu bar item running.
- **Launch at login** starts the menu bar application for the current user.
- **Quit** removes the menu bar item, but the privileged helper continues enforcing an already-active safety policy.
- **Restore Keep Awake after reboot** controls system behavior independently from launch at login and is disabled by default.

## Install

Continuum runs on Apple Silicon MacBooks with macOS 15 or later. Hardware testing primarily uses an M5. Installation requires administrator approval to install `/Applications/Continuum.app` and register the system service that monitors power and temperature and manages sleep.

**Only source installation is available today.** Until a notarized DMG appears on [GitHub Releases](https://github.com/eddysaynun/Continuum/releases), use the source instructions below.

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

Enter your administrator password when prompted. Continuum opens in the menu bar. Keep the clone for updates and removal. Running `make build` alone lets you preview the interface without installing the helper.

### Install from a DMG once available

1. Download `Continuum-<version>-arm64.dmg` and its matching `.dmg.sha256` file from the official release assets. No developer tools are required.
2. In the download directory, run `shasum -a 256 -c Continuum-<version>-arm64.dmg.sha256`, replacing `<version>` with the actual version. Check for `OK`.
3. Open the DMG, double-click the `.pkg`, and authorize the macOS Installer. Keep the lid open throughout installation.
4. Open Continuum from Applications. Check for “已就绪” (Ready) and valid temperature and power readings in the menu bar before enabling Keep Awake.

> [!WARNING]
> A checksum only checks that your download matches the published file. Stop if verification fails or macOS reports an unidentified developer, malware, or a damaged package. Verify the source and signature. Leave Gatekeeper enabled. Files ending in `-local.dmg` are unnotarized local test builds. [Apple safety guidance](https://support.apple.com/en-us/102445)

## Update the app and helper

Choose **打开详情 → … → 检查更新** to check manually. Enable **每天自动检查更新** to let Sparkle check about every 24 hours while the app runs. This is off by default. **版本记录** shows the current version and opens GitHub Releases.

After you confirm an update, Sparkle downloads the complete PKG. The feed and package require signatures. macOS still requires administrator authorization for installation. Keep Awake delays updates. The feed has no public installers yet. Earlier builds need one manual upgrade to a version with Sparkle.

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

Manual fan control is intentionally unavailable. Continuum reads the current fan speed every three seconds while leaving fan management to macOS; it never writes SMC fan values. The read-only key handling follows the approach used by [Stats](https://github.com/exelban/stats/blob/master/SMC/smc.swift).

## Development

```sh
make test    # run the zero-dependency safety state-machine self-check
make probe   # read temperature, battery, sleep status, and current fan RPM
make build   # create and verify the signed release app bundle
make dmg           # build a local PKG, DMG, and disk image checksum
make test-updates  # check and download in isolation without installing
```

Automated build and test targets do not change the live sleep or fan state. Do not run the helper executable directly without a probe flag; launchd owns its installed lifecycle.

### macOS installer

Run `make dmg` on Apple Silicon. The `*-local.dmg` is for local testing only. Its installer lacks a Developer ID signature and Apple notarization, so macOS may block it. Keep these test builds off GitHub Releases.

For a distribution build, configure the Developer ID Application and Developer ID Installer certificates and private keys in Keychain, along with a `notarytool` credentials profile. Export the full certificate names as `APP_SIGN_IDENTITY` and `INSTALLER_SIGN_IDENTITY`, and the profile name as `NOTARY_PROFILE`. Run `make release-dmg` to sign the PKG and DMG, submit both to Apple for notarization, staple the tickets, and check Gatekeeper acceptance. This command does not publish to GitHub.

## Project status

Continuum is source-distributed software under active hardware validation. See the [update test and release guide](docs/updates.md). The current release does not include notarized downloads, sensor history, custom fan curves, Intel Mac validation, or App Store distribution.

Security issues should be reported according to [SECURITY.md](SECURITY.md). Contributions are described in [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Continuum is available under the [MIT License](LICENSE).
