# When to run a protected trial

**Keep a person at the console until the entire recovery path has worked on this installation.** This design can recover unattended only while each dependency below holds. Maintain a separate way to regain control after failure.

## Hardware admission

1. Inventory the SMBus function using a PCI viewer. On Linux, use `lspci -nn -s 00:14.0` and compare vendor, device, class and revision to the [register contract](../docs/architecture.md). Check your board documentation for watchdog ownership, decode, reset routing and resolution. Firmware may intercept writes or clear state on reset. Refuse an existing watchdog owner.
2. Inspect the PM access path and the revision-specific return exception in [fch.h](../efi/fch.h). The driver performs privileged I/O and physical memory writes. A matching PCI ID only passes a filter. On another board, obtain its register documentation, verify decode and fired semantics locally and model the return transition in the host tests before attempting a reset. Never widen the exception to accept an unexplained register change.
3. Use a supported image trust policy and a persistent route through OpenCore on both legs. Prove the picker and Windows startup recovery with working files. Avoid firmware updates, queued one-shots, other boot managers, pending OS updates and competing recovery tasks.
4. Require sustained wall power and battery telemetry. The guard samples AC before staging and again before writing the request. Every battery must report PowerOnline true and supply Discharging and DischargeRate. A full battery can report Discharging true with zero drain and pass. Positive drain while discharging blocks the run. Missing readings fail closed. An unplug after arming cannot cancel a timer.

## Trial discipline

- Treat the candidate as privileged code. Keep the driver, runtime, routing, Windows path and immediate dependencies identical. Never test changes that might prevent the return leg unattended. Protect the backup separately from the ESP.
- Start with the [60-second procedure](../docs/install.md). A stage 2 under the same installation and candidate permits one 1200-second attempt. Check actual route logs and file restoration before spending that ticket. Repeat after every trial, change or failure.
- A running OS has no keepalive. Avoid sleep, hibernation, long writes, installations and any operation that cannot tolerate a sudden reset. The workload must leave time to return through the driver. The timer starts inside EFI.
- Require a fresh macOS stage 1 observation before starting a remote workload. If the OS never responds, rely only on the already tested deadline and your independent recovery channel. A Windows script cannot retroactively protect a hung boot.
- Stop on missing, stale or malformed evidence. Preserve the backup and journal. Use [manual recovery](../docs/recovery.md) before changing pins, tasks or firmware. Never automate repeated attempts.
