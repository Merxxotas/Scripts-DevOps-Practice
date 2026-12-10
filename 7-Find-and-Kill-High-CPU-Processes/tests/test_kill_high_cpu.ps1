# Test Suite: test_kill_high_cpu.ps1

$ErrorActionPreference = "Continue"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$KillerScript = Join-Path (Split-Path -Parent $ScriptDir) "kill_high_cpu.ps1"
$TestSandbox = Join-Path ([System.IO.Path]::GetTempPath()) ("test_kill_high_cpu_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TestSandbox -Force | Out-Null

$script:PassedCount = 0
$script:FailedCount = 0
$script:LastStdout = ""
$script:LastStderr = ""
$script:LastExitCode = 0

function Invoke-Killer {
    param([string[]]$ScriptArgs)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "pwsh"
    if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        $psi.FileName = "powershell"
    }
    $psi.Arguments = "-NoProfile -File `"$KillerScript`" " + ($ScriptArgs -join " ")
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
        Write-Host "[PASS] $Label" -ForegroundColor Green; $script:PassedCount++
    } else {
        Write-Host "[FAIL] $Label (expected '$Expected', got '$Actual')" -ForegroundColor Red; $script:FailedCount++
    }
}

function Assert-Match {
    param([string]$Haystack, [string]$Needle, [string]$Label)
    if ($Haystack -like "*$Needle*") {
        Write-Host "[PASS] $Label" -ForegroundColor Green; $script:PassedCount++
    } else {
        Write-Host "[FAIL] $Label (missing '$Needle')" -ForegroundColor Red; $script:FailedCount++
    }
}

function Assert-Path {
    param([string]$Path, [string]$Label)
    if (Test-Path -LiteralPath $Path) {
        Write-Host "[PASS] $Label" -ForegroundColor Green; $script:PassedCount++
    } else {
        Write-Host "[FAIL] $Label (file missing: $Path)" -ForegroundColor Red; $script:FailedCount++
    }
}

# Test 1: help
Invoke-Killer -ScriptArgs @("-Help")
Assert-Equal 0 $script:LastExitCode "Test 1a: -Help exits 0"
Assert-Match $script:LastStdout "Usage" "Test 1b: help shows usage"

# Test 2: invalid threshold (negative)
Invoke-Killer -ScriptArgs @("-CpuThreshold", "-5")
Assert-Equal 1 $script:LastExitCode "Test 2: negative threshold exits 1"

# Test 3: non-numeric threshold
Invoke-Killer -ScriptArgs @("-CpuThreshold", "abc")
Assert-Equal 1 $script:LastExitCode "Test 3: non-numeric threshold exits 1"

# Test 4: dry-run (no kills) exits 0
Invoke-Killer -ScriptArgs @("-DryRun")
Assert-Equal 0 $script:LastExitCode "Test 4a: dry-run exits 0"
Assert-Match $script:LastStdout "DRY RUN" "Test 4b: dry-run label"

# Test 5: audit log with dry-run
$audit = Join-Path $TestSandbox "audit.log"
Invoke-Killer -ScriptArgs @("-DryRun", "-AuditLog", $audit)
Assert-Equal 0 $script:LastExitCode "Test 5a: audit dry-run exits 0"
Assert-Path $audit "Test 5b: audit file created"

# Test 6: verbose dry-run
Invoke-Killer -ScriptArgs @("-DryRun", "-Verbose")
Assert-Equal 0 $script:LastExitCode "Test 6: verbose dry-run exits 0"

# Test 7: -Json and -Csv escape quotes, backslashes, and spaces in process names
$pwCmd = if (Get-Command pwsh -EA SilentlyContinue) { "pwsh" } else { "powershell" }
$shim = 'function Get-Process { [pscustomobject]@{ Id=99999; ProcessName="app`"q\n space"; StartTime=(Get-Date).AddSeconds(-10); CPU=9.0 } }; '
$jOut = (& $pwCmd -NoProfile -NonInteractive -Command "$shim& '$KillerScript' -DryRun -CpuThreshold 10 -Json" | Out-String)
try {
    $jObj = $jOut | ConvertFrom-Json -ErrorAction Stop
    Assert-Equal $true ($jObj.candidates -is [array]) "Test 7a0: 1-candidate JSON keeps array"
    Assert-Equal 'app"q\n space' $jObj.candidates[0].comm "Test 7a: -Json round-trips escaped comm"
} catch { Write-Host "[FAIL] Test 7a: invalid JSON ($($_.Exception.Message))" -ForegroundColor Red; $script:FailedCount++ }
$cOut = (& $pwCmd -NoProfile -NonInteractive -Command "$shim& '$KillerScript' -DryRun -CpuThreshold 10 -Csv" | Out-String)
$cRows = @($cOut | ConvertFrom-Csv)
Assert-Equal 1 $cRows.Count "Test 7b: -Csv has 1 row"
Assert-Equal 'app"q\n space' $cRows[0].comm "Test 7c: -Csv round-trips escaped comm"
$wrapFail = Join-Path $TestSandbox "fail_wrap.ps1"
@(
    'param([string]$Target, [string]$Mode)'
    'function Get-Process { [pscustomobject]@{ Id=9999999; ProcessName=("app" + [char]34 + "fail"); StartTime=(Get-Date).AddSeconds(-10); CPU=9.0 } }'
    '$sb = [scriptblock]::Create((Get-Content -Raw -LiteralPath $Target))'
    'if ($Mode -eq "csv") { & $sb -AutoKill -CpuThreshold 10 -Csv } else { & $sb -AutoKill -CpuThreshold 10 -Json }'
    'exit $LASTEXITCODE'
) | Set-Content -LiteralPath $wrapFail
function Invoke-WrapMode {
    param([string]$Mode)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $pwCmd
    $psi.Arguments = "-NoProfile -NonInteractive -File `"$wrapFail`" -Target `"$KillerScript`" -Mode $Mode"
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $null = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return @{ Code = $p.ExitCode; Out = $out }
}
$jfRes = Invoke-WrapMode -Mode "json"
Assert-Equal 2 $jfRes.Code "Test 7d: kill failure -Json exits 2"
$jfObj = $jfRes.Out | ConvertFrom-Json -ErrorAction Stop
Assert-Equal "partial" $jfObj.outcome "Test 7e: kill failure -Json outcome partial"
Assert-Equal 'app"fail' $jfObj.candidates[0].comm "Test 7f: kill failure -Json escaped comm"
$cfRes = Invoke-WrapMode -Mode "csv"
Assert-Equal 2 $cfRes.Code "Test 7g: kill failure -Csv exits 2"
Assert-Equal "failed" (@($cfRes.Out | ConvertFrom-Csv)[0].action) "Test 7h: kill failure -Csv action failed"

# Summary
Write-Host ""
Write-Host "========================================"
Write-Host "Tests Passed: $script:PassedCount" -ForegroundColor Green
Write-Host "Tests Failed: $script:FailedCount" -ForegroundColor Red
Write-Host "========================================"

Remove-Item -Recurse -Force $TestSandbox -ErrorAction SilentlyContinue

if ($script:FailedCount -gt 0) { exit 1 }
exit 0