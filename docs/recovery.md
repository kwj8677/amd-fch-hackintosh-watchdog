# Recovery at the console

**Stop the experiment.** If the watchdog might still be counting, prepare for another reset. Keep the machine on AC. Use the independently tested rescue path if the normal picker or Windows boot fails.

## Windows is reachable

Open elevated x64 Windows PowerShell in the protected installation directory. Wait for any active restore to finish. The exclusive lock rejects concurrent operations.

```powershell
.\Guard-Template.ps1 -Mode Status
Get-ScheduledTask -TaskName FchWatchdogReturn | Get-ScheduledTaskInfo
Get-Content .\pending.json
Get-FileHash .\backup.plist
```

The task and journal normally disappear after success. Inspect Task Scheduler history for failures. If startup missed the mount, re-establish the same ESP mapping and check its partition ID against the original settings. After a **different** Windows boot, retry the journal locally:

```powershell
.\Guard-Template.ps1 -Mode Resume
.\Guard-Template.ps1 -Mode Status
```

| Symptom | Action |
|---|---|
| No AC or no telemetry | Check charger and BatteryStatus in root/wmi. An absent reading blocks Arm. Restoration can run on battery. |
| Different boot views or hash | Recheck both boot logs, routing and device paths. Inspect changed files offline before generating new pins. |
| Stage 1 on Windows, stage 5 or another reset | Treat the timer as potentially live. Use the bench platform's documented shutdown and isolation procedure. Check the driver on the return path and PM decode before further boots. |
| Stage 4, stale or missing receipt | Look for an unconsumed request, wrong option, failed variable deletion, blocked driver or failed receipt write. The stable file can already be back. Keep the failure evidence. |
| Stage 3 after Selftest | Windows returned without a fired flag. Review early restarts, reset semantics and possible firmware clearing. No trial ticket. |
| Unknown live hash or damaged backup | Preserve the unexpected file. Use the offline stable copy, verify it independently and inspect the ESP before resuming. |
| Script refused by startup policy | Check SYSTEM access, signing policy, startup history and the task action. Use the previously tested rescue environment for restoration. |

## Windows never starts

1. Use the independent EFI or firmware picker to reach recovery media. Keep the candidate off the automatic path. Check power and timer state before writing files.
2. Identify the ESP by partition ID. Copy the current file aside. Compare the offline stable copy or `backup.plist` with the original Stable pin. Replace the active `EFI/OC/config.plist` and verify the destination. If other files changed, restore the complete audited EFI from your own backup.
3. Inspect HanRequest, HanResult, OCBtNext and both boot views with a trusted UEFI variable viewer. Compare the [namespace and bytes](architecture.md) against the private pending request. Preserve the receipt. Clear only a positively attributed leftover request and one-shot, then check both Next views. Never erase all NVRAM to clear a single request. A stale stage 1 can trigger another stop attempt.
4. Boot the stable Windows route. Inspect Status and try Resume if the journal survives. If evidence is irrecoverable, record a failed experiment. Only after independently confirming the timer is stopped, stable hash, default route and empty request and Next views, archive the whole installation privately and retire the owned task.

```powershell
$job = Get-ScheduledTask -TaskPath '\' -TaskName FchWatchdogReturn
$job.Actions | Format-List Execute,Arguments
$job.Principal | Format-List UserId
```

Check that this is your SYSTEM action running the installed script with Resume. To retire that verified task interactively:

```powershell
$job | Unregister-ScheduledTask -Confirm
```

Keep unresolved stage 1, 4 or 5 blocked until the cause is understood and the hardware is safe. The guard intentionally has no override. For removal, return to your verified pre-installation EFI on both legs, remove the watchdog driver entry and file together, verify ordinary boots and retain a private recovery archive.
