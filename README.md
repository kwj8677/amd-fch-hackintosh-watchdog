# AMD FCH Watchdog for OpenCore

[![MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE) [![UEFI x64](https://img.shields.io/badge/UEFI-x64-555)](docs/architecture.md)

[한국어](README.ko.md) · [v1.0.0](CHANGELOG.md) · [MIT](LICENSE) · [Lab evidence](docs/evidence.md)

**Give a risky boot one chance.** Windows saves the working OpenCore configuration and selects macOS once. An x64 EFI driver starts an AMD chipset timer before the OS loads. If execution stalls, the timer can reset the machine. On the way back, OpenCore loads the driver again and Windows restores the saved configuration.

```text
 Windows            OpenCore          macOS
  backup + task ---> arm timer ------> trial
                                         |
  restore + log <--- sample + stop <-----+ reset / reboot
```

### Two returns on the bench

- **60 s self-test** · The timer expired. Windows came back automatically and restored the stable configuration.
- **1200 s Tahoe trial** · macOS read 1198 s remaining on the hardware counter. Then SSH dropped. The machine returned to Windows and restored the stable EFI configuration with **zero human steps**. Both runs recorded stage 2 and count 0.

The [hardware observations](docs/evidence.md) belong to the lab guard. The public adaptation has passed simulation.

### Safety rules

- **Power** · Require AC and battery telemetry. A discharging flag with zero drain on AC passes.
- **Files** · Pin the stable and candidate configurations and EFI executables with SHA-256.
- **Route** · Keep Windows first. Select macOS for one boot only.
- **Proof** · Restoration requires a matching stage 2/3 receipt and public guard verification (`chain=True`). Each trial spends one matching stage 2 self-test ticket.
- **Deadline** · No extensions. Even a responsive system can reset at expiry.

Save work before arming. A broken candidate can strand the machine before the driver loads or before Windows starts. Keep an independent bootable EFI and local console access.

### Try the recovery path on a development machine

From the repository root with PowerShell 7, or use Windows PowerShell 5.1 and replace `pwsh` with `powershell.exe`.

```sh
pwsh -NoProfile -File windows/Guard-Template.ps1 -Mode Simulate
```

Look for `PASS`. The simulation swaps temporary files, injects firmware responses and exercises the real journal and receipt checks. It needs no administrator privileges. For the C mocks and byte-for-byte x64 build on Linux:

```sh
python3 -B tests/test_contract.py
bash efi/test.sh
bash efi/build.sh
(cd release && sha256sum -c SHA256SUMS)
```

Use GCC for the mocks and Clang 22 with lld-link for the image. Set `SDK` to a toolchain prefix containing `bin` and `lib64` if needed. The build compares its output to the [shipped driver](release/HanWdt1200.efi).

### Before touching firmware

Only one hardware setup has a documented round trip: **ASUS VivoBook X512DA, Ryzen 5 3500U, BIOS 318, OpenCore 1.0.8**. See the [record and limits](docs/evidence.md).

1. [Check the board and recovery policy](policy/watchdog-policy.md). The image requires routed option **0080** and Windows first inside OpenCore.
2. [Prepare the ESP and Windows guard](docs/install.md). Pin your own files and boot entries, then rehearse recovery locally.
3. [Read the protocol](docs/architecture.md) before interpreting a reset. Stage 2 means fired. Stage 3 means stopped without the fired flag.
4. [Recover manually](docs/recovery.md) if a gate fails or Windows cannot complete restoration.

Only the active OpenCore plist is rolled back. Keep drivers, extensions and firmware settings fixed during the trial. Supply your own OpenCore installation and validated configurations.
