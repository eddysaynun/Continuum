# Continuum

[English](README.md) | [简体中文](README.zh-CN.md)

Continuum is a native macOS menu bar utility that keeps a MacBook running after the lid closes, while restoring normal sleep before low battery or excessive heat becomes dangerous.

It is designed as a safer replacement for leaving this command enabled indefinitely:

```sh
sudo pmset -a disablesleep 1
```

## What it does

- Keeps closed-lid sleep disabled when you explicitly enable **Keep Awake**.
- Continues protecting the Mac after the GUI quits through a small root-owned LaunchDaemon.
- Immediately restores normal sleep below 20% battery or at the configured temperature limit (85°C by default, adjustable from 75–90°C).
- Restores sleep if battery or temperature sensors are unavailable for 15 seconds.
- Supports optional launch at login and a separate, off-by-default “restore after reboot” setting.
- Uses the system appearance and accent color, with no telemetry or network access.

Continuum leaves fan control in macOS automatic mode on hardware where a safe write/read/reset capability cannot be verified. Manual fan control is currently unavailable on the tested M5 MacBook Pro; the application reports this honestly instead of writing undocumented values.

## Requirements

- macOS 15 or newer
- Apple Silicon MacBook (M5 is the current validation target)
- Apple Command Line Tools; the full Xcode application is not required

Install the tools once if needed:

```sh
xcode-select --install
```

## Build and run

```sh
git clone https://github.com/YOUR_ACCOUNT/Continuum.git
cd Continuum
make test
make build
open build/Continuum.app
```

The uninstalled app can show its interface, but its privileged helper is unavailable. Install it to control closed-lid sleep.

## Install

```sh
make install
```

The install target builds locally, asks for administrator access, installs the app in `/Applications`, installs the helper and LaunchDaemon, restores `SleepDisabled=0`, then opens Continuum. Local builds use an ad-hoc signature and require no Apple Developer account.

The helper keeps monitoring when the window or menu bar app is closed. Enable **Launch at login** inside Continuum if you want the menu bar control after login. This is independent from **Restore Keep Awake after reboot**, which is off by default.

## Uninstall

```sh
make uninstall
```

Removal stops the helper, restores `SleepDisabled=0`, and removes the application, system state, helper, daemon, and current user's login item.

If an interrupted install or removal ever leaves lid sleep disabled, recover manually with:

```sh
sudo pmset -a disablesleep 0
```

## Safety behavior

When a safety limit is reached, Continuum forces `SleepDisabled=0` and latches the event. It does not automatically re-enable Keep Awake after conditions recover; acknowledge the event and enable it again. Continuum does not call `pmset sleepnow`, so an open Mac is not put to sleep unexpectedly.

Temperature data comes from the local IOKit HID sensor service and battery data from IOKit power-source APIs. No sensor data leaves the Mac. If critical readings cannot be verified, Keep Awake fails closed.

## Security model

The GUI never executes privileged commands. The helper exposes a narrow XPC protocol and accepts only the root-owned installed Continuum binary whose code requirement was recorded at install time. It invokes `/usr/bin/pmset` with fixed arguments and exposes no shell, command path, environment, or raw hardware-key operation.

See [SECURITY.md](SECURITY.md) for reporting security issues.

## Development

```sh
make test    # zero-dependency safety state-machine self-check
make probe   # read-only temperature, battery, and current SleepDisabled probes
make build   # release app bundle and signature verification
```

`make probe` is read-only. Automated build and test targets do not modify the live sleep or fan state. Do not run the helper executable directly without a probe flag; the installed LaunchDaemon owns its lifecycle.

## Limitations

- Closed-lid operation itself is a macOS private behavior controlled through `pmset` and may change between releases.
- Sensor discovery uses IOKit interfaces that Apple does not document as a public third-party API.
- Manual fan control is disabled until a safe capability probe is implemented and verified on each supported hardware family.
- The first release has no notarized download, auto-update, history, custom fan curves, Intel validation, or App Store distribution.

## License

MIT
