# Security Policy

## Supported versions

Security fixes are provided on the latest revision of the default branch.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting for this repository. Do not open a public issue for a vulnerability involving the privileged helper, XPC authentication, installer ownership, or command execution.

Include the macOS version, Mac model, Continuum revision, reproduction steps, and observed result. Do not include serial numbers, hardware UUIDs, usernames, or unrelated logs.

## Operational recovery

If Continuum cannot restore normal sleep, run:

```sh
sudo pmset -a disablesleep 0
```

Continuum does not install kernel extensions. The privileged helper has no networking or update installation API. The menu bar app checks a signed Sparkle feed on GitHub when requested or when automatic updates are enabled (off by default). Automatic updates download eligible signed packages in the background. Installing the package requires administrator authorization. Like other HTTPS requests these expose the client IP and user agent to the host. System profiling is off. No sensor readings or sleep settings are submitted.

The app requires a matching feed bundle identifier and EdDSA signatures on both the feed and full package. A failed feed signature does not expire into a fallback mode. Keep the signing key separate from the repository. Local tests generate disposable keys, use a separate bundle identifier, and stop before installer authorization.

## Local data in the development build

The helper stores machine-wide preferences, recovery state, a boot-session identifier and the 20 most recent events in `/Library/Application Support/Continuum/state.json`. The directory and file have modes `0700` and `0600`. The installed app can display and clear this shared history for local users. Entries contain event time and reason, available temperature and battery readings, battery and thermal thresholds and, where applicable, session options or the time of verified recovery. Clearing history leaves safety settings intact and requires any latched event to be acknowledged.

The menu bar app keeps a rolling hour of sensor samples in memory. It drops them on exit. Notification and menu bar preferences belong to the current macOS user. Local notifications are opt-in and may be visible on the lock screen, depending on system settings.

The diagnostics sheet reads system state without changing power settings. The copy action uses an allowlist of version and availability fields. It excludes raw errors, the boot identifier, sensor values, logs, file paths, and session records. It writes to the system clipboard only on user request.
