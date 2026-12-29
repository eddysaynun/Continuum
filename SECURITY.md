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
