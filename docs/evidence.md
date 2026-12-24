# What the lab actually saw

One ASUS VivoBook X512DA, Ryzen 5 3500U, BIOS 318, OpenCore 1.0.8, macOS Tahoe and Windows. The operator used the original Windows guard and the image in [release](../release/SHA256SUMS). The public guard is a new integration. The table transcribes observations from private records without copying their installation identifiers.

| Record | Observation | Interpretation |
|---|---|---|
| Round 55 | Policy and launcher notes describe an earlier, roughly 40-minute timer. | Historical motivation. The release uses two different limits. |
| Round 56, 60 s | Arm log reports AC and a one-shot. Windows saw mode 1, stage 2, control 2, count 0. The candidate and pending task were still visible at one poll. Later the same attempt had a verified default Windows path, stable readback, no Next, task or pending state, and a saved proof. | The successful receipt belongs to the later completed attempt. An older failed chain in the same log cannot qualify it. No independent exact wall-clock interval is inferred. |
| Round 58, B2, 1200 s | macOS read a matching mode 2 stage 1 receipt showing **1198 seconds remaining** on the hardware counter. The SSH workload connection dropped (exit 255). Windows returned and restored the stable configuration without operator steps. Windows later read the same attempt at stage 2, control 2, count 0. The default Windows route and stable digest matched, and one-shot and recovery state were clear. | Armed, fired, returned and restored. The record also includes a TLB flush timeout panic. The fired bit cannot identify the cause of the stall or establish an exact reset timestamp. |
| Other runs | Stage 3 returns included counts of 752 and 927 in round 56, and 774 in round 58. | Remaining time and no fired bit. These returns offer no evidence of expiration. |

The hardware evidence covers this particular layout and driver. No claim of long-term reliability, sleep/S3 behavior, compatibility with other macOS releases, firmware, boards, revisions or alternate boot routes. The public template does not inherit the lab's private log matchers, boot-path allowlist or per-extension manifest. Reproduce the route and file checks independently on your machine.

## What to save locally

Keep the arming request, known file pins, both picker logs, optional macOS stage 1 output, Windows JSON receipt and post-restore Status together. A request is 34 hex characters, including its mode. Compare every character. A reboot without a matched return can still leave the stable file restored. Preserve that distinction in any report. Publish only a manually redacted summary.

### Reading the chain flag

The lab guard correlated OpenCore logs on both boots. The public guard records a Boolean `chain` in the archived receipt and prints `RESTORED chain=True` when Windows crossed the boot boundary, found the request already consumed, matched its mode and ID to a stopped stage 2 or 3 result, rechecked both routed views and empty Next variables, and read back the stable file against its pin. Stage 3 qualifies for restoration only. A ticket requires stage 2. The public flag cannot establish the picker selection or successful macOS startup.
