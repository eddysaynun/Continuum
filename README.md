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
- Local-only operation with no telemetry, accounts, cloud service, or network access.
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

## Requirements

- macOS 15 or later
- Apple Silicon MacBook; M5 is the current hardware validation target
- Apple Command Line Tools

Install the command-line tools once if necessary:

```sh
xcode-select --install
```

## Quick start

After cloning the repository:

```sh
cd Continuum
make test
make build
open build/Continuum.app
```

The locally built app can be opened for interface inspection, but system control requires the privileged helper installed by `make install`.

## Install

```sh
make install
```

The installer builds and validates the application, requests administrator privileges, installs the required background components, and opens Continuum for the current user.

The installed application is located at `/Applications/Continuum.app`. No Apple Developer account is required for a source build.

## Update

From a clean clone, update the current branch and reinstall with one command:

```sh
make update
```

The command stops if the working tree contains local changes and only accepts a fast-forward update.

## Uninstall and recovery

```sh
make uninstall
```

Removal restores normal system sleep behavior and removes Continuum, its background components, system state, and the current user's login item.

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
```

Automated build and test targets do not change the live sleep or fan state. Do not run the helper executable directly without a probe flag; launchd owns its installed lifecycle.

## Project status

Continuum is source-distributed software under active hardware validation. The current release does not include notarized downloads, automatic updates, sensor history, custom fan curves, Intel Mac validation, or App Store distribution.

Security issues should be reported according to [SECURITY.md](SECURITY.md). Contributions are described in [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Continuum is available under the [MIT License](LICENSE).
