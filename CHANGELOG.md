# v1.0.0 · One-shot recovery

First public release of **amd-fch-hackintosh-watchdog** under [MIT](LICENSE).

- x64 AMD FCH boot-service driver, [release image](release/HanWdt1200.efi), [SHA-256](release/SHA256SUMS), host mocks and deterministic build recipe.
- [Windows guard](windows/Guard-Template.ps1) with local pins, two profiles, startup restoration, proof matching and an isolated simulator.
- [Read-only macOS check](macos/verify.py), [bench guide](docs/install.md) and [recovery playbook](docs/recovery.md).

**Compatibility boundary** · The binary expects routed option 0080. The timer can reset a responsive machine. The [hardware record](docs/evidence.md) covers the original lab installation. The generalized guard still needs Windows and firmware validation on the target system.
