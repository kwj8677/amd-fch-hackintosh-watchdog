#requires -Version 5.1
<#
.SYNOPSIS
Protect one routed OpenCore boot and restore the saved plist on Windows startup.
.DESCRIPTION
Use Simulate without elevation. Inventory prints routed load-option hashes.
Dry and Status inspect the configured installation. Arm forces a restart with
-RestartNow. Resume is the SYSTEM startup entry and can be retried locally.
.EXAMPLE
.\Guard-Template.ps1 -Mode Simulate
.EXAMPLE
.\Guard-Template.ps1 -Mode Dry -Profile Selftest
#>
[CmdletBinding()]
param(
    [ValidateSet('Simulate','Inventory','Status','Dry','Arm','Resume')]
    [string]$Mode = 'Dry',
    [ValidateSet('Selftest','Trial')][string]$Profile = 'Selftest',
    [switch]$RestartNow
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$mock = $Mode -eq 'Simulate'
$task = 'FchWatchdogReturn'
$oc = '{4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102}'
$fw = '{8BE4DF61-93CA-11D2-AA0D-00E098032B8C}'
$han = '{78F63922-7812-4EFD-9223-757EEEDC2810}'
$driver = 'HanWdt1200.efi'
$slot = '8000'
$number = if ($Profile -eq 'Selftest') { '01' } else { '02' }

function Hex([byte[]]$data) {
    [BitConverter]::ToString($data).Replace('-','')
}
function Bytes([string]$value) {
    if ($value -notmatch '^([0-9a-f]{2})+$') { throw 'Invalid hex' }
    [byte[]]$data = for ($i=0; $i -lt $value.Length; $i+=2) {
        [Convert]::ToByte($value.Substring($i,2),16)
    }
    return ,$data
}
function Digest($file) {
    (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
}
function CheckFile($file,$pin) {
    if ($pin -notmatch '^[a-f0-9]{64}$' -or (Digest $file) -ne $pin) {
        throw "SHA-256 mismatch: $file"
    }
}
function PublishFile($source,$destination,$pin) {
    CheckFile $source $pin
    $temp = "$destination.new"
    [IO.File]::Copy($source,$temp,$true)
    CheckFile $temp $pin
    if ($mock) {
        Move-Item -LiteralPath $temp -Destination $destination -Force
    } elseif (![FchApi]::MoveFileEx($temp,$destination,9)) {
        throw "MoveFileEx failed for $destination"
    }
    CheckFile $destination $pin
}
function SaveJson($path,$obj) {
    $tmp = "$path.new"
    [IO.File]::WriteAllText($tmp,($obj | ConvertTo-Json -Compress))
    [IO.File]::Move($tmp,$path)
}
function LoadJson($path) {
    [IO.File]::ReadAllText($path) | ConvertFrom-Json
}
function ReadVar($name,$space=$han) {
    if ($mock) { return $vars[$name] }
    $buf = New-Object byte[] 8192
    [uint32]$attr = 0
    $n = [FchApi]::GetFirmwareEnvironmentVariableEx($name,$space,$buf,$buf.Length,[ref]$attr)
    $err = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
    if (!$n -and $err -eq 203) { return $null }
    if (!$n -or $attr -ne 7) { throw "$name read error $err, attributes $attr" }
    [BitConverter]::ToString($buf,0,$n).Replace('-','')
}
function WriteVar($name,$value) {
    $space = if ($name -eq 'OCBtNext') { $oc } else { $han }
    if ($mock) {
        $vars[$name] = $value
        if ($name -eq 'OCBtNext') { $vars.BootNext = $value }
    } else {
        [byte[]]$data = @(0)
        $size = 0
        if ($value) {
            $data = Bytes $value
            $size = $data.Length
        }
        if (![FchApi]::SetFirmwareEnvironmentVariableEx($name,$space,$data,$size,7)) {
            throw "$name write error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
        }
    }
    if ((ReadVar $name $space) -ne $value) { throw "$name readback failed" }
}
function RequirePower {
    $status = if ($mock) { $power } else {
        Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus
    }
    if (!$status) { throw 'Missing battery telemetry' }
    foreach ($battery in $status) {
        # Full batteries can report Discharging with a zero rate on AC.
        if ($battery.PowerOnline -ne $true -or $null -eq $battery.Discharging -or
            $null -eq $battery.DischargeRate -or $battery.DischargeRate -lt 0 -or
            ($battery.Discharging -and $battery.DischargeRate -gt 0)) {
            throw 'AC not confirmed'
        }
    }
}
function Route {
    $order = ReadVar OCBtOrder $oc
    if (!$order -or $order -ne (ReadVar BootOrder $fw) -or $order -notmatch '^([a-f0-9]{4})+$') {
        throw 'Boot views disagree or are invalid'
    }
    $map = [ordered]@{}
    foreach ($item in [regex]::Matches($order,'....')) {
        $id = $item.Value.Substring(2) + $item.Value.Substring(0,2)
        $raw = ReadVar "OCBt$id" $oc
        if (!$raw -or $raw -ne (ReadVar "Boot$id" $fw) -or $map.Contains($id)) {
            throw "Invalid routed entry $id"
        }
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $map[$id] = Hex ($sha.ComputeHash((Bytes $raw))) } finally { $sha.Dispose() }
    }
    return $map
}
function CheckRoute {
    $map = Route
    $ids = @($map.GetEnumerator() | ForEach-Object { $_.Name })
    if (($ids -join ',') -ne $cfg.Order -or $ids[0] -eq '0080' -or !$map.Contains('0080') -or
        $map[$ids[0]] -ne $cfg.WindowsHash -or $map['0080'] -ne $cfg.TargetHash -or
        $cfg.WindowsHash -eq $cfg.TargetHash) { throw 'Route changed' }
}
function CheckIdle {
    if ((ReadVar OCBtNext $oc) -or (ReadVar BootNext $fw) -or (ReadVar HanRequest)) {
        throw 'Outstanding request or one-shot'
    }
}
function Receipt {
    $raw = ReadVar HanResult
    if (!$raw) { return }
    if ($raw -notmatch '^0[12][a-f0-9]{32}0[1-5][a-f0-9]{24}$') { throw 'Malformed result' }
    $b = Bytes $raw
    [pscustomobject]@{
        Request=$raw.Substring(0,34)
        Stage=[int]$b[17]
        PM=[BitConverter]::ToUInt32($b,18)
        Control=[BitConverter]::ToUInt32($b,22)
        Count=[BitConverter]::ToUInt32($b,26)
    }
}
function CheckReturn($r,$request) {
    if (!$r -or $r.Request -ne $request -or $r.Stage -notin 2,3 -or
        ($r.Control -band 1) -or ([bool]($r.Control -band 2) -ne ($r.Stage -eq 2)) -or
        $r.Count -gt 65535) { throw 'Unproven return' }
}
function BootId {
    if ($mock) { return $epoch }
    (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToUniversalTime().Ticks.ToString()
}
function FindJob {
    if ($mock) { return $registered }
    Get-ScheduledTask -TaskPath '\' | Where-Object TaskName -eq $task
}
function CheckJob {
    $job = FindJob
    if (!$job) { throw 'Missing restore task' }
    if ($mock) { return }
    if (@($job.Actions).Count -ne 1 -or $job.Actions[0].Execute -ne $exe -or
        $job.Actions[0].Arguments -cne $arguments -or $job.Principal.UserId -notin 'SYSTEM','S-1-5-18' -or
        @($job.Triggers).Count -ne 1 -or $job.Triggers[0].CimClass.CimClassName -ne 'MSFT_TaskBootTrigger' -or
        !$job.Settings.Enabled -or !$job.Triggers[0].Enabled) { throw 'Unexpected task definition' }
}
function InstallJob {
    if ($mock) { $script:registered = $true; return }
    $action = New-ScheduledTaskAction -Execute $exe -Argument $arguments
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RestartCount 5 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $task -TaskPath '\' -Action $action -Trigger (New-ScheduledTaskTrigger -AtStartup) -Settings $settings -User SYSTEM -RunLevel Highest | Out-Null
}
function RemoveJob {
    CheckJob
    if ($mock) { $script:registered = $false; return }
    Unregister-ScheduledTask -TaskPath '\' -TaskName $task -Confirm:$false
    if (FindJob) { throw 'Task still present' }
}
function Preflight {
    RequirePower
    CheckRoute
    CheckIdle
    if ((FindJob) -or (Test-Path $pending)) { throw 'Recovery pending' }
    $r = Receipt
    if ($r) { CheckReturn $r $r.Request }
    CheckFile $live $cfg.Stable
    if ($cfg.Stable -eq $cfg.Candidate) { throw "Use a distinct candidate" }
    CheckFile $source $cfg.Candidate
    CheckFile $efi $cfg.Driver
    CheckFile $loader $cfg.OpenCore
    CheckFile $runtime $cfg.Runtime
    if ($number -eq '02') {
        $proof = LoadJson $ticket
        if ($proof.chain -isnot [bool] -or !$proof.chain -or $proof.Stage -ne 2 -or $proof.Stable -ne $cfg.Stable -or $proof.Fingerprint -ne $fingerprint -or $proof.Request -notmatch '^01[a-f0-9]{32}$') {
            throw 'Run a matching Selftest first'
        }
        CheckReturn $r $proof.Request
        if ($r.Stage -ne 2) { throw 'Selftest did not fire' }
    }
}
function Restore($rollback) {
    $j = LoadJson $pending
    if (!$rollback -and (BootId) -eq $j.Boot) { throw 'Still on arming boot' }
    CheckFile $backup $j.Stable
    if (!(Test-Path $live)) { PublishFile $backup $live $j.Stable }
    $current = Digest $live
    if ($current -eq $j.Candidate) { PublishFile $backup $live $j.Stable }
    CheckFile $live $j.Stable

    # Restore first, even if the receipt is missing. Never clear an unrelated target.
    $req = ReadVar HanRequest
    $next = ReadVar OCBtNext $oc
    $other = ReadVar BootNext $fw
    if (!$rollback -and $req) { throw 'Request was not consumed before Windows' }
    if ($req -and $req -ne $j.Request) { throw 'Foreign request' }
    if ($next -and $next -eq $slot -and $other -eq $slot -and
        ($rollback -or $req -eq $j.Request)) { WriteVar OCBtNext $null }
    if ($req) { WriteVar HanRequest $null }
    CheckIdle
    if (!$rollback) {
        CheckRoute
        CheckFile $efi $cfg.Driver
        CheckFile $loader $cfg.OpenCore
        CheckFile $runtime $cfg.Runtime
        if ($j.Fingerprint -ne $fingerprint) { throw 'Installation changed' }
        $r = Receipt
        CheckReturn $r $j.Request
        $record = @{chain=$true; Request=$j.Request; Stage=$r.Stage; Control=$r.Control; Count=$r.Count
            Fingerprint=$fingerprint; Stable=$j.Stable; Utc=[datetime]::UtcNow.ToString('o')}
        $path = Join-Path $root "$($j.Request).json"
        if (!(Test-Path $path)) { SaveJson $path $record }
        $saved = LoadJson $path
        if ($saved.chain -isnot [bool] -or !$saved.chain -or $saved.Request -ne $j.Request -or $saved.Fingerprint -ne $fingerprint -or
            $saved.Stage -ne $r.Stage -or $saved.Stable -ne $j.Stable -or
            $saved.Control -ne $r.Control -or $saved.Count -ne $r.Count) {
            throw 'Conflicting archived receipt'
        }
        if ($j.Request.StartsWith('01') -and $r.Stage -eq 2 -and !(Test-Path $ticket)) {
            SaveJson $ticket $record
        }
        "RESTORED chain=True stage=$($r.Stage) request=$($j.Request)"
    }
    if (FindJob) { RemoveJob }
    Remove-Item -LiteralPath $pending
}
function Arm {
    Preflight
    $request = $number + [guid]::NewGuid().ToString('N')
    PublishFile $live $backup $cfg.Stable
    if (Test-Path $ticket) { Remove-Item -LiteralPath $ticket }
    SaveJson $pending @{Request=$request; Boot=(BootId); Stable=$cfg.Stable
        Candidate=$cfg.Candidate; Fingerprint=$fingerprint}
    try {
        InstallJob
        CheckJob
        PublishFile $source $live $cfg.Candidate
        RequirePower
        CheckRoute
        CheckIdle
        Write-Host "request=$request"
        WriteVar HanRequest $request
        WriteVar OCBtNext $slot
        if ((ReadVar BootNext $fw) -ne $slot) { throw 'Routing failed' }
        CheckFile $live $cfg.Candidate
        CheckFile $efi $cfg.Driver
        CheckFile $loader $cfg.OpenCore
        CheckFile $runtime $cfg.Runtime
        CheckFile $backup $cfg.Stable
        CheckJob
        RequirePower
        if (!$mock) { Restart-Computer -Force -ErrorAction Stop }
    } catch {
        $failure = $_
        Restore $true
        throw $failure
    }
}
function MustBlock([scriptblock]$action) {
    try { & $action } catch { return }
    throw "Expected rejection: $action"
}
function Simulate {
    $script:vars = @{ OCBtOrder='34128000'; BootOrder='34128000'; OCBt1234='AA'
        Boot1234='AA'; OCBt0080='BB'; Boot0080='BB' }
    $script:registered = $false
    $script:power = [pscustomobject]@{PowerOnline=$true; Discharging=$true; DischargeRate=0}
    $script:epoch = 'A'
    $script:cfg = @{ Order='1234,0080'; WindowsHash=(Route)['1234']; TargetHash=(Route)['0080'] }
    foreach ($file in @($live,$source,$efi,$loader,$runtime)) {
        [IO.File]::WriteAllText($file,[IO.Path]::GetFileName($file))
    }
    $cfg.Stable = Digest $live
    $cfg.Candidate = Digest $source
    $cfg.Driver = Digest $efi
    $cfg.OpenCore = Digest $loader
    $cfg.Runtime = Digest $runtime
    $script:fingerprint = Digest $loader
    $script:number = '02'
    MustBlock { Preflight }
    $script:number = '01'
    $power.PowerOnline = $false
    MustBlock { Preflight }
    $power.PowerOnline = $true
    $power.DischargeRate = 1
    MustBlock { Preflight }
    $power.DischargeRate = $null
    MustBlock { Preflight }
    $power.DischargeRate = 0
    Preflight
    $vars.BootNext = 'FFFF'
    MustBlock { Preflight }
    $vars.BootNext = $null
    $vars.Boot1234 = 'CC'
    MustBlock { Preflight }
    $vars.Boot1234 = 'AA'
    $pin = $cfg.Driver
    $cfg.Driver = '0'*64
    MustBlock { Preflight }
    $cfg.Driver = $pin
    Arm
    MustBlock { Preflight }
    $owned = $vars.HanRequest
    $vars.HanRequest = '01' + ('F'*32)
    MustBlock { Restore $true }
    if ($vars.HanRequest -ne ('01' + ('F'*32))) { throw 'Foreign request deleted' }
    $vars.HanRequest = $owned
    Restore $true
    Preflight
    foreach ($stage in '02','03') {
        Arm
        $id = $vars.HanRequest
        if (!$registered -or $vars.BootNext -ne $slot -or $id.Length -ne 34 -or
            !$id.StartsWith($number)) { throw 'Incomplete arm' }
        CheckFile $live $cfg.Candidate
        MustBlock { Restore $false }
        WriteVar HanRequest $null
        WriteVar OCBtNext $null
        $script:epoch += 'B'
        $vars.HanRequest = $id
        MustBlock { Restore $false }
        if ($vars.HanRequest -ne $id) { throw 'Unconsumed request hidden' }
        WriteVar HanRequest $null
        $vars.HanResult = 'FF'
        MustBlock { Receipt }
        [IO.File]::WriteAllText($live,'unexpected')
        MustBlock { Restore $false }
        if ([IO.File]::ReadAllText($live) -ne 'unexpected') { throw 'Unknown file overwritten' }
        PublishFile $source $live $cfg.Candidate
        $vars.HanResult = $id + '01' + '00000000010000003A000000'
        MustBlock { Restore $false }
        CheckFile $live $cfg.Stable
        if (!$registered -or !(Test-Path $pending)) { throw 'Lost journal' }
        foreach ($bad in '04','05') {
            $vars.HanResult = $id + $bad + ('0'*24)
            MustBlock { Restore $false }
        }
        $vars.HanResult = $id + '02' + ('0'*24)
        MustBlock { Restore $false }
        $tail = if ($stage -eq '02') { '0200000000000000' } else { '0000000007000000' }
        $vars.HanResult = $id + $stage + '00000000' + $tail
        MustBlock { CheckReturn (Receipt) ('0'*34) }
        Restore $false
        if ($registered -or (Test-Path $pending) -or !(Test-Path (Join-Path $root "$id.json"))) {
            throw 'Cleanup or evidence failed'
        }
        $archive = LoadJson (Join-Path $root "$id.json")
        if ($archive.chain -ne $true) { throw 'Missing chain proof' }
        $script:number = '02'
    }
    MustBlock { Preflight }
    'PASS: AC, routing, pins, rollback, boot boundary, stages 1-5, proof and cleanup'
}

if ($mock) {
    $root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($root)
    $dir = $root
} else {
    if ($env:OS -ne 'Windows_NT' -or ![Environment]::Is64BitProcess) { throw 'Use elevated x64 Windows PowerShell' }
    if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Use Windows PowerShell 5.1 for real modes' }
    $root = $PSScriptRoot
    $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '-NoProfile -NonInteractive -File "' + $PSCommandPath + '" -Mode Resume'
    if (!('FchApi' -as [type])) {
        Add-Type @'
using System.Runtime.InteropServices;
public static class FchApi {
    [DllImport("ntdll.dll")]
    public static extern int RtlAdjustPrivilege(int id, bool enable, bool thread, out bool old);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode,SetLastError=true)]
    public static extern int GetFirmwareEnvironmentVariableEx(string n,string g,[Out] byte[] b,int size,out uint attr);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode,SetLastError=true)]
    public static extern bool SetFirmwareEnvironmentVariableEx(string n,string g,byte[] b,int size,uint attr);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode,SetLastError=true)]
    public static extern bool MoveFileEx(string source,string target,uint flags);
}
'@
    }
    $old = $false
    if ([FchApi]::RtlAdjustPrivilege(22,$true,$false,[ref]$old)) { throw 'Firmware privilege unavailable' }
    if ($Mode -eq 'Inventory') {
        $entries = Route
        foreach ($entry in $entries.GetEnumerator()) { "$($entry.Name) $($entry.Value)" }
        return
    }
    $settings = Join-Path $root 'local.psd1'
    $cfg = Import-PowerShellDataFile -Path $settings
    $fingerprint = (Digest $settings) + (Digest $PSCommandPath)
    if ($cfg.Letter -notmatch '^[A-Z]$' -or !$cfg.Partition -or
        [guid](Get-Partition -DriveLetter $cfg.Letter).Guid -ne [guid]$cfg.Partition) { throw 'Wrong or unavailable ESP' }
    $dir = "$($cfg.Letter):\EFI\OC"
}
$live = Join-Path $dir 'config.plist'
$source = Join-Path $root 'candidate.plist'
$backup = Join-Path $root 'backup.plist'
$pending = Join-Path $root 'pending.json'
$ticket = Join-Path $root 'selftest.json'
$efi = Join-Path $dir "Drivers/$driver"
$loader = Join-Path $dir 'OpenCore.efi'
$runtime = Join-Path $dir 'Drivers/OpenRuntime.efi'
if ($mock) {
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path $efi))
        Simulate
    } finally { [IO.Directory]::Delete($root,$true) }
    return
}

$lock = [IO.File]::Open((Join-Path $root 'guard.lock'),'OpenOrCreate','ReadWrite','None')
try {
    switch ($Mode) {
        Status {
            [pscustomobject]@{ Pending=(Test-Path $pending); Task=[bool](FindJob); Live=(Digest $live)
                Request=(ReadVar HanRequest); Next=(ReadVar OCBtNext $oc); FirmwareNext=(ReadVar BootNext $fw) }
            Receipt
        }
        Dry { Preflight; "Dry PASS $Profile" }
        Arm {
            if (!$RestartNow) { throw 'Arm requires -RestartNow' }
            Arm
        }
        Resume { if (Test-Path $pending) { Restore $false } }
    }
} finally { $lock.Dispose() }
