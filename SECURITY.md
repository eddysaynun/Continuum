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

Continuum does not install kernel extensions and does not access the network.
