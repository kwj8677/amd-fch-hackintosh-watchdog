# Bench guide · from a stable pair to one trial

Read the [policy](../policy/watchdog-policy.md) first. Use a spare, backed-up system. Every real command here assumes elevated, **64-bit Windows PowerShell 5.1**, UEFI Windows via OpenCore and a laptop reporting AC through WMI. Save work. Arm forces an immediate restart.

## 1 · Prove the route independently

Keep an offline copy of the whole ESP and boot it from removable media. Practice replacing the live plist and starting Windows from that copy. Disable Fast Startup, sleep and automatic updates during the experiment. Have disk recovery material available offline.

Use your own OpenCore build, its matching OpenRuntime and validator. On the test layout the firmware launches OpenCore every time, including after a cold reset. In both configs:

- Enable `Misc → Boot → LauncherOption = Full` (the value is a string) and `UEFI → Quirks → RequestBootVarRouting = true`. Use normal persistent UEFI variables. Avoid NVRAM emulation, reset tools or filters that change the protocol variables.
- In `UEFI → Drivers`, enable `HanWdt1200.efi` first and `OpenRuntime.efi` second, in the same loading phase, with no arguments. Put the [release image](../release/HanWdt1200.efi) in the OC Drivers directory. Check the [digest](../release/SHA256SUMS). Validate both configurations with your matching ocvalidate. Keep Windows bootable with both.
- Confirm with your own picker, boot entries and fresh debug logs that the first routed option selects Windows by default, **Boot0080** selects the intended macOS installation, and the watchdog loads before OpenRuntime on both legs. Test an ordinary macOS to Windows reboot locally. Inspect the device paths privately. Inventory returns hashes, so it cannot identify an OS for you.
- Use a persistent ESP drive letter assigned to the correct GPT partition and available to SYSTEM at startup. A temporary mount in your terminal is insufficient. Rehearse a startup read and a Windows boot after an unplanned restart before relying on this path.

If the target has another number, stop. The binary reads two literal bytes. Editing the guard alone can boot your candidate without a timer.

## 2 · Install outside the checkout

Use a fresh, administrator-controlled directory on a fixed local NTFS drive. Check that ordinary users cannot replace its contents or any parent. SYSTEM will execute the script at startup. Review downloaded files and follow local execution policy. Keep this directory and its journals private.

```powershell
$guard = Join-Path $env:ProgramFiles 'FchWatchdog'
New-Item -ItemType Directory -Path $guard -ErrorAction Stop
Copy-Item .\windows\Guard-Template.ps1 $guard
Copy-Item .\windows\example.psd1 (Join-Path $guard 'local.psd1')
Set-Location $guard
.\Guard-Template.ps1 -Mode Inventory
```

Inventory prints entry IDs and SHA-256 of each complete load option. Both Windows API views must agree. Fill `Order` with every ID as displayed, four digits each, comma-separated without spaces. Set `WindowsHash` from the verified first entry and `TargetHash` from 0080. These pins protect the two endpoints. Other entries are checked for identity between views and order only.

Save your independently validated trial plist here as `candidate.plist`. For the first test, use a known bootable copy with only a harmless comment change so the files have distinct hashes. A new candidate requires another self-test.

```powershell
$letter = Read-Host 'Persistent ESP letter without colon'
(Get-Partition -DriveLetter $letter).Guid
$oc = "${letter}:\EFI\OC"
Get-FileHash "$oc\config.plist", ".\candidate.plist", "$oc\OpenCore.efi", "$oc\Drivers\OpenRuntime.efi", "$oc\Drivers\HanWdt1200.efi" | Format-List Path,Hash
notepad.exe .\local.psd1
```

Enter `Letter` and `Partition` from the above. Map the five hashes in order to `Stable`, `Candidate`, `OpenCore`, `Runtime`, `Driver`. Compare with trusted originals before accepting any pin. The driver field ships with the release digest. Inspect any difference. The guard trusts your local configuration.

### Rehearse the startup identity

With the stable installation and no pending trial, test Status as SYSTEM. This temporary task only inspects state and writes a private transcript. Run it once immediately and once after an ordinary Windows restart. A successful start in your interactive session alone cannot prove the ESP will mount in time.

```powershell
$probe = 'FchWatchdogMountCheck'
$file = Join-Path $guard 'Guard-Template.ps1'
$log = Join-Path $guard 'mount-check.log'
$app = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$arg = '-NoProfile -NonInteractive -Command "& ''{0}'' -Mode Status *>> ''{1}''"' -f $file,$log
$action = New-ScheduledTaskAction -Execute $app -Argument $arg
Register-ScheduledTask -TaskName $probe -Trigger (New-ScheduledTaskTrigger -AtStartup) -Action $action -User SYSTEM -RunLevel Highest
Start-ScheduledTask -TaskName $probe
```

Wait for completion, check the live hash and idle fields, then restart normally. After startup run the following from the installation directory. Check for two successful observations and verify the task action before removing your probe.

```powershell
Get-Content .\mount-check.log
Get-ScheduledTaskInfo -TaskName FchWatchdogMountCheck
(Get-ScheduledTask -TaskName FchWatchdogMountCheck).Actions
Unregister-ScheduledTask -TaskName FchWatchdogMountCheck -Confirm
```

## 3 · Prove a reset in person

```powershell
.\Guard-Template.ps1 -Mode Status
.\Guard-Template.ps1 -Mode Dry -Profile Selftest
```

Dry reads files, power, tasks and firmware. It may create an empty lock file. It cannot prove write access, actual selection, timer behavior or startup execution. Check that the machine is idle on AC and arrange to capture the printed request locally. **The next command restarts Windows and intends to cause a hardware reset even if macOS is healthy.**

```powershell
.\Guard-Template.ps1 -Mode Arm -Profile Selftest -RestartNow
```

Observe the picker and let the timer expire. Windows must return through OpenCore. Wait for Task Scheduler, then run:

```powershell
.\Guard-Template.ps1 -Mode Status
Get-Content .\selftest.json
Get-FileHash "$oc\config.plist"
```

Require the same request, stage 2, stable hash, empty Next views, no request, task or pending file. Review both fresh boot logs. A fired flag alone cannot tell which OS loaded. If anything disagrees, follow [recovery](recovery.md).

## 4 · Spend the proof once

```powershell
.\Guard-Template.ps1 -Mode Dry -Profile Trial
.\Guard-Template.ps1 -Mode Arm -Profile Trial -RestartNow
```

Capture the new request. In macOS, mount the correct ESP read-only using your own partition identifier. With Python 3 and the helper available locally, run from the project root:

```sh
diskutil list
printf 'ESP device identifier: '; read -r esp
sudo diskutil mount readOnly "$esp"
printf 'Path to active config.plist: '; read -r config
printf 'Request from Arm: '; read -r request
printf 'Pinned candidate SHA-256: '; read -r pin
sudo python3 macos/verify.py "$request" "$config" "$pin"
```

Keep the output privately. The initial sample is already old by the time you read it. Budget from the restart and return early with a normal restart while responsive. A missing or mismatched snapshot means stop the workload and return immediately. Use Status and compare the request-named JSON with the stage 1 observation. Review [stage meanings](architecture.md) before the next run.
