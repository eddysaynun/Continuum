# Contributing

Contributions are welcome, especially hardware validation and safety fixes.

1. Install Apple Command Line Tools.
2. Run `make test` and `make build` before opening a pull request.
3. Keep privileged operations fixed and typed; never add a generic shell or raw-command API.
4. Do not claim temperature or fan support without readback evidence from the named Mac model and macOS version.
5. Keep build and automated tests read-only with respect to live sleep and fan state.

For manual fan support, a contribution must verify hardware minimum/maximum RPM, bounded write, readback, and restoration to automatic mode on every failure path. GPL code must not be copied or linked into this MIT project.
