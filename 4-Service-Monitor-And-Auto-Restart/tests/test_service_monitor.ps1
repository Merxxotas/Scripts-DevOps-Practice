# Test Suite: test_service_monitor.ps1
# Description: Automated integration and unit test suite for service_monitor.ps1.
#              Drives the public interface: flags, exit codes and output.
#              Uses a runtime-discovered service for existence-dependent paths
#              so the suite stays portable across Windows and Linux (pwsh).

$ErrorActionPreference = "Continue"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$MonitorScript = Join-Path (Split-Path -Parent $ScriptDir) "service_monitor.ps1"
$TestSandbox = Join-Path ([System.IO.Path]::GetTempPath()) ("test_service_monitor_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TestSandbox -Force | Out-Null

$script:PassedCount = 0
$script:FailedCount = 0
$script:LastStdout = ""
$script:LastStderr = ""
$script:LastExitCode = 0

function Invoke-Monitor {
    param([string[]]$ScriptArgs)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "pwsh"
    if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        $psi.FileName = "powershell"
    }
    $psi.Arguments = "-NoProfile -File `"$MonitorScript`" " + ($ScriptArgs -join " ")
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $proc = [System.Diagnostics.Process]::Start($psi)
    $script:LastStdout = $proc.StandardOutput.ReadToEnd()
    $script:LastStderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    $script:LastExitCode = $proc.ExitCode
    if ($script:LastStderr) {
        Write-Host "STDERR: $($script:LastStderr)" -ForegroundColor DarkYellow
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Label)
    if ($Expected -eq $Actual) {
        Write-Host "[PASS] $Label" -ForegroundColor Green
        $script:PassedCount++
    } else {
        Write-Host "[FAIL] $Label (expected '$Expected', got '$Actual')" -ForegroundColor Red
        $script:FailedCount++
    }
}

function Assert-Match {
    param([string]$Haystack, [string]$Needle, [string]$Label)
    if ($Haystack -like "*$Needle*") {
        Write-Host "[PASS] $Label" -ForegroundColor Green
        $script:PassedCount++
    } else {
        Write-Host "[FAIL] $Label (missing '$Needle')" -ForegroundColor Red
        $script:FailedCount++
    }
}

function Assert-Path {
    param([string]$Path, [string]$Label)
    if (Test-Path -LiteralPath $Path) {
        Write-Host "[PASS] $Label" -ForegroundColor Green
        $script:PassedCount++
    } else {
        Write-Host "[FAIL] $Label (file missing: $Path)" -ForegroundColor Red
        $script:FailedCount++
    }
}

# Discover a service that exists on this host for existence-dependent tests.
$existingService = $null
$stoppedService = $null
try {
    $existingService = (Get-Service | Where-Object { $_.Name -match '^[a-zA-Z0-9_.-]+$' } | Select-Object -First 1).Name
    $stoppedService = (Get-Service | Where-Object { $_.Name -match '^[a-zA-Z0-9_.-]+$' -and $_.Status -eq 'Stopped' } | Select-Object -First 1).Name
} catch {
    $existingService = $null
    $stoppedService = $null
}

# Test 1: help
Invoke-Monitor -ScriptArgs @("-Help")
Assert-Equal 0 $script:LastExitCode "Test 1a: -Help exits 0"
Assert-Match $script:LastStdout "Usage" "Test 1b: help shows usage"

# Test 2: invalid service name
Invoke-Monitor -ScriptArgs @("-ServiceName", "bad/name")
Assert-Equal 1 $script:LastExitCode "Test 2: invalid service name exits 1"

# Test 3: service not found
Invoke-Monitor -ScriptArgs @("-ServiceName", "NonExistentServiceXYZ123")
Assert-Equal 1 $script:LastExitCode "Test 3: missing service exits 1"

# Test 4: running/existing service path (if available)
if ($existingService) {
    Invoke-Monitor -ScriptArgs @("-ServiceName", $existingService)
    # Either 0 (running) or 2 (down and restart failed) is acceptable here.
    if ($script:LastExitCode -eq 0 -or $script:LastExitCode -eq 2) {
        Write-Host "[PASS] Test 4: existing service exits 0 or 2" -ForegroundColor Green
        $script:PassedCount++
    } else {
        Write-Host "[FAIL] Test 4: existing service unexpected exit $($script:LastExitCode)" -ForegroundColor Red
        $script:FailedCount++
    }
}

# Test 5: dry-run (prefer a stopped service so a restart is planned)
$drSvc = if ($stoppedService) { $stoppedService } else { $existingService }
if ($drSvc) {
    Invoke-Monitor -ScriptArgs @("-ServiceName", $drSvc, "-DryRun")
    Assert-Equal 0 $script:LastExitCode "Test 5a: dry-run exits 0"
    Assert-Match $script:LastStdout "DRY RUN" "Test 5b: dry-run label"
}

# Test 6: bad max-retries (0) - ValidateRange blocks 0? range starts 1, so 0 invalid -> error exit 1
Invoke-Monitor -ScriptArgs @("-ServiceName", "NonExistentServiceXYZ123", "-MaxRetries", "0")
Assert-Equal 1 $script:LastExitCode "Test 6: zero max-retries exits 1"

# Test 7: bad retry-delay negative
Invoke-Monitor -ScriptArgs @("-ServiceName", "NonExistentServiceXYZ123", "-RetryDelaySeconds", "-1")
Assert-Equal 1 $script:LastExitCode "Test 7: negative retry-delay exits 1"

# Test 8: audit log with existing service (if available)
if ($existingService) {
    $audit = Join-Path $TestSandbox "audit.log"
    Invoke-Monitor -ScriptArgs @("-ServiceName", $existingService, "-AuditLog", $audit, "-DryRun")
    Assert-Equal 0 $script:LastExitCode "Test 8a: audit run exits 0"
    Assert-Path $audit "Test 8b: audit file created"
}

# Test 9: verbose
if ($existingService) {
    Invoke-Monitor -ScriptArgs @("-ServiceName", $existingService, "-Verbose", "-DryRun")
    Assert-Equal 0 $script:LastExitCode "Test 9: verbose exits 0"
}

# Test 10: skipped (unknown-option binding is platform-dependent)

# Test 11: -Json dry-run outputs JSON
if ($existingService) {
    Invoke-Monitor -ScriptArgs @("-ServiceName", $existingService, "-DryRun", "-Json")
    Assert-Equal 0 $script:LastExitCode "Test 11a: -Json dry-run exits 0"
    Assert-Match $script:LastStdout '"outcome": "dry-run"' "Test 11b: json dry-run outcome"
    $j11 = $script:LastStdout | ConvertFrom-Json -ErrorAction Stop
    Assert-Equal $existingService $j11.service "Test 11c: -Json parses cleanly"
}

# Test 12: -Csv dry-run outputs header + row
if ($existingService) {
    Invoke-Monitor -ScriptArgs @("-ServiceName", $existingService, "-DryRun", "-Csv")
    Assert-Equal 0 $script:LastExitCode "Test 12a: -Csv dry-run exits 0"
    Assert-Match $script:LastStdout "service,max_retries,retry_delay" "Test 12b: csv header"
    Assert-Match $script:LastStdout "dry-run" "Test 12c: csv outcome"
    $c12 = @($script:LastStdout | ConvertFrom-Csv)
    Assert-Equal $existingService $c12[0].service "Test 12d: -Csv parses cleanly"
}

# Test 12e: shimmed Get-Service exercises -Json and -Csv across platforms
$pwCmd = if (Get-Command pwsh -EA SilentlyContinue) { "pwsh" } else { "powershell" }
$svcShim = 'function Get-Service { [pscustomobject]@{ Name="nginx"; Status="Running" } }; '
$jSvc = (& $pwCmd -NoProfile -NonInteractive -Command "$svcShim& '$MonitorScript' -ServiceName 'nginx' -DryRun -Json" | Out-String)
$jObjSvc = $jSvc | ConvertFrom-Json -ErrorAction Stop
Assert-Equal "nginx" $jObjSvc.service "Test 12e: shimmed -Json parses cleanly"
$cSvc = (& $pwCmd -NoProfile -NonInteractive -Command "$svcShim& '$MonitorScript' -ServiceName 'nginx' -DryRun -Csv" | Out-String)
$cRowSvc = @($cSvc | ConvertFrom-Csv)
Assert-Equal "nginx" $cRowSvc[0].service "Test 12f: shimmed -Csv parses cleanly"
$failWrap = Join-Path $TestSandbox "svc_fail_wrap.ps1"
@(
    'param([string]$Target, [string]$Mode)'
    'function Get-Service { [pscustomobject]@{ Name="nginx"; Status="Stopped" } }'
    'function Start-Service { throw "start denied" }'
    '$sb = [scriptblock]::Create((Get-Content -Raw -LiteralPath $Target))'
    'if ($Mode -eq "csv") { & $sb -ServiceName "nginx" -MaxRetries 1 -RetryDelaySeconds 0 -Csv } else { & $sb -ServiceName "nginx" -MaxRetries 1 -RetryDelaySeconds 0 -Json }'
    'exit $LASTEXITCODE'
) | Set-Content -LiteralPath $failWrap
function Invoke-SvcWrap {
    param([string]$Mode)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $pwCmd
    $psi.Arguments = "-NoProfile -NonInteractive -File `"$failWrap`" -Target `"$MonitorScript`" -Mode $Mode"
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd(); $null = $p.StandardError.ReadToEnd(); $p.WaitForExit()
    return @{ Code = $p.ExitCode; Out = $out }
}
$jfSvc = Invoke-SvcWrap -Mode "json"
Assert-Equal 2 $jfSvc.Code "Test 12g: shimmed fail -Json exits 2"
Assert-Equal "failed" ($jfSvc.Out | ConvertFrom-Json -ErrorAction Stop).outcome "Test 12h: shimmed fail -Json outcome"
$cfSvc = Invoke-SvcWrap -Mode "csv"
Assert-Equal 2 $cfSvc.Code "Test 12i: shimmed fail -Csv exits 2"
Assert-Equal "failed" (@($cfSvc.Out | ConvertFrom-Csv)[0].outcome) "Test 12j: shimmed fail -Csv outcome"

# Test 12k-12n: shimmed tricky service name covers running, restarted, and -Verbose
$trickySvc = "app.1-svc_test"
$runWrap = Join-Path $TestSandbox "svc_tricky_wrap.ps1"
@(
    'param([string]$Target, [string]$Mode, [string]$InitialStatus, [string]$SvcName)'
    '$script:nextStatus = $InitialStatus'
    'function Get-Service { param([string]$Name, $ErrorAction)'
    '    $o = [pscustomobject]@{ Name = $Name; Status = $InitialStatus }'
    '    $o | Add-Member -MemberType ScriptMethod -Name Refresh -Value { $this.Status = $script:nextStatus }'
    '    return $o'
    '}'
    'function Start-Service { param([string]$Name, $ErrorAction) $script:nextStatus = "Running" }'
    'function Write-EventLog { param($LogName,$Source,$EventId,$EntryType,$Message,$ErrorAction) }'
    '$sb = [scriptblock]::Create((Get-Content -Raw -LiteralPath $Target))'
    'if ($Mode -eq "csv") { & $sb -ServiceName $SvcName -MaxRetries 2 -RetryDelaySeconds 0 -Verbose -Csv }'
    'else { & $sb -ServiceName $SvcName -MaxRetries 2 -RetryDelaySeconds 0 -Verbose -Json }'
    'exit $LASTEXITCODE'
) | Set-Content -LiteralPath $runWrap
foreach ($pair in @(
    @{ Status = "Running"; Mode = "json"; Expected = "running|0"; Label = "Test 12k: tricky running -Json" }
    @{ Status = "Running"; Mode = "csv";  Expected = "running|0"; Label = "Test 12l: tricky running -Csv" }
    @{ Status = "Stopped"; Mode = "json"; Expected = "restarted|1"; Label = "Test 12m: tricky restarted -Json" }
    @{ Status = "Stopped"; Mode = "csv";  Expected = "restarted|1"; Label = "Test 12n: tricky restarted -Csv" }
)) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $pwCmd
    $psi.Arguments = ("-NoProfile -NonInteractive -File `"$runWrap`" -Target `"$MonitorScript`" " +
        "-Mode $($pair.Mode) -InitialStatus $($pair.Status) -SvcName `"$trickySvc`"")
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd(); $null = $p.StandardError.ReadToEnd(); $p.WaitForExit()
    Assert-Equal 0 $p.ExitCode "$($pair.Label) exits 0"
    if ($pair.Mode -eq "json") {
        $obj = $out | ConvertFrom-Json -ErrorAction Stop
        Assert-Equal "$trickySvc|$($pair.Expected)" "$($obj.service)|$($obj.outcome)|$($obj.retries_used)" $pair.Label
    } else {
        $row = @($out | ConvertFrom-Csv)[0]
        Assert-Equal "$trickySvc|$($pair.Expected)" "$($row.service)|$($row.outcome)|$($row.retries_used)" $pair.Label
    }
}

# Test 13: -Json and -Csv mutually exclusive
Invoke-Monitor -ScriptArgs @("-ServiceName", "NonExistentServiceXYZ123", "-Json", "-Csv")
Assert-Equal 1 $script:LastExitCode "Test 13: mutual exclusion exits 1"

# Summary
Write-Host ""
Write-Host "========================================"
Write-Host "Tests Passed: $script:PassedCount" -ForegroundColor Green
Write-Host "Tests Failed: $script:FailedCount" -ForegroundColor Red
Write-Host "========================================"

Remove-Item -Recurse -Force $TestSandbox -ErrorAction SilentlyContinue

if ($script:FailedCount -gt 0) { exit 1 }
exit 0