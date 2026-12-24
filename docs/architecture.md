# Two boots, one receipt

[Guard](../windows/Guard-Template.ps1) · [UEFI entry](../efi/efi.c) · [FCH access](../efi/fch.h)

```mermaid
stateDiagram-v2
    [*] --> Stable
    Stable --> Pending: AC + route + pins / backup and journal
    Pending --> Armed: verify task and swap / request then Next
    Pending --> Stable: synchronous rollback succeeds
    Armed --> Counting: consume request / sample stage 1
    Armed --> Investigate: stage 4 or 5
    Counting --> Fired: return driver sees fired / stage 2
    Counting --> Stopped: return without fired / stage 3
    Counting --> Investigate: cannot sample or stop / stage 5
    Fired --> Restored: Windows startup
    Stopped --> Restored: Windows startup
    Investigate --> Held: Windows reachable / restore known file and retain journal
    Restored --> Stable: verify receipt and route / archive and clean
    Restored --> Held: conflicting evidence
```

These transitions need another firmware pass and a functioning Windows startup. A missed driver load can bypass Counting entirely. The guard writes a verified backup and pending journal before replacing the live file. It uses a same-directory temporary copy and MoveFileEx with replace and write-through. Firmware, disk and Task Scheduler cannot commit atomically.

## Wire format

All variables use attributes **7** (nonvolatile, boot-service, runtime). Delete with size zero and the same attributes. Verify absence. Multi-byte integers are little-endian. The request ID is raw hex in display order, without GUID field swapping.

| Namespace | Names | Meaning |
|---|---|---|
| `78F63922-7812-4EFD-9223-757EEEDC2810` | HanRequest, HanResult | 17-byte command, 30-byte receipt |
| `4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102` | OCBtOrder, OCBt####, OCBtNext | OpenCore vendor view |
| `8BE4DF61-93CA-11D2-AA0D-00E098032B8C` | BootOrder, Boot####, BootNext | Global view through runtime routing |

The guard writes only HanRequest and OCBtNext. The fixed target is **80 00** (option 0080). It verifies both Next views and never rewrites the persistent order. Matching views alone cannot establish the physical firmware default.

| Offset | Size | Payload |
|---:|---:|---|
| 0 | 1 | 1 = 60 seconds, 2 = 1200 seconds |
| 1 | 16 | Fresh opaque identifier. Both messages share bytes 0–16 |
| 17 | 1 | Result only, stage |
| 18 | 4 | PM registers 00–03 |
| 22 | 4 | Watchdog timer control (WTC) |
| 26 | 4 | Counter sample |

The driver checks sizes and attributes, consumes the request and confirms deletion. A valid prior stage 1 takes priority, even over a new request. With no request and no outstanding arm it returns success without programming hardware. A different well-formed target can consume the request without arming. For an invalid trial with the pinned target, it attempts to erase Next and calls ResetSystem with cold reset (0), or shutdown (2) if deletion fails. A missing request alone does not prevent a one-shot boot.

| Stage | Interpretation |
|---|---|
| 1 | Counter decreased by 1–4 across a 2.1 s stall. Receipt read back. |
| 2 | Return sample succeeded and fired bit was set. |
| 3 | Return sample succeeded with fired bit clear. Reset cause unknown. |
| 4 | Rejected request or arm/sample/record failure with no reported stop error. |
| 5 | Stop or return access failed. Timer state uncertain. |

The second sample overwrites the first. Firmware writes can fail, including on the return path, so stale stage 1 is possible. Capture [stage 1](../macos/verify.py) separately. The request correlates observations without authenticating them.

## Register contract

PCI mechanism 1 at 00:14.0 must yield 1022:790b, class 0c0500, revision 49–fe (hex). Before 51 the driver uses CD6/CD7 indexed PM access, otherwise FED80300. PM00 bit 7 selects FEB00000. Older silicon can use FED80B00 via PM04 bit 1. Newer silicon may need a decode write before the first snapshot. PM03 low nibble 3 selects the assumed seconds resolution.

WTC at base + 0 uses bit 0 for enable, bit 1 for fired (write one to clear), bit 2 for action (zero for reset), bit 3 as a blocker and bit 7 for reload. Count lives at +4. Arm acknowledges any old fired flag before writing the count, enabling and reloading. Stop masks out 0x83 when writing so the fired indication survives. Successful arming leaves the resolution programmed. On return, one specific revision 61 decode transition permits a temporary PM00 write followed by restoration. Inspect the exact comparison in [fch_return](../efi/fch.h) before any port.

| Internal return | Meaning |
|---|---|
| 0 | Success |
| 1 / 2 | PCI mismatch / unreadable PM |
| 3 / 4 | No usable decode / invalid snapshot |
| 5 / 6 | Stop or decode restore failed / timeout outside 1–65535 |
| 7 / 8 | Already running / setup or control validation failed |
| 9 / 10 | Start verification failed, stop succeeded / stop failed |

These are internal C codes. Only the stage and snapshots cross into Windows. The EFI entry returns success on its normal paths. An abort calls firmware reset.

## Windows trust boundary

The startup task runs as SYSTEM and retries failures. Resume compares boot timestamps, restores the pinned backup over the pinned candidate or a missing file, and refuses an unknown live hash. Restoration precedes receipt validation. A matching terminal result, idle variables, unchanged installation and pinned route allow the guard to write a request-named receipt and remove the task and journal.

A fired self-test creates a single-use ticket bound to the settings and script digests. A trial requires the same current firmware receipt and consumes the ticket before staging. The guard relies on local ACLs, operator review of the actual picker path and an unchanged ESP. It does not parse OpenCore logs or validate all dependencies. A confirmed receipt cannot prove macOS reached user space.

### Reading the chain flag

The lab guard correlated OpenCore logs on both boots. The public guard records a Boolean `chain` in the archived receipt and prints `RESTORED chain=True` when Windows crossed the boot boundary, found the request already consumed, matched its mode and ID to a stopped stage 2 or 3 result, rechecked both routed views and empty Next variables, and read back the stable file against its pin. Stage 3 qualifies for restoration only. A ticket requires stage 2. The public flag cannot establish the picker selection or successful macOS startup.
