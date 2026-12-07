# Test Suite: test_k8s_monitor.ps1

$ErrorActionPreference = "Continue"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$K8sScript = Join-Path (Split-Path -Parent $ScriptDir) "k8s_monitor.ps1"
$TestSandbox = Join-Path ([System.IO.Path]::GetTempPath()) ("test_k8s_monitor_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TestSandbox -Force | Out-Null

$script:PassedCount = 0
$script:FailedCount = 0
$script:LastStdout = ""
$script:LastStderr = ""
$script:LastExitCode = 0

function Invoke-Monitor {
    param([string[]]$ScriptArgs, [string]$MockPods = $null, [string]$MockDeleteExit = "")
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "pwsh"
    if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        $psi.FileName = "powershell"
    }
    $psi.Arguments = "-NoProfile -File `"$K8sScript`" " + ($ScriptArgs -join " ")
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    if ($PSBoundParameters.ContainsKey("MockPods")) {
        $psi.EnvironmentVariables["K8S_MONITOR_MOCK_PODS"] = $MockPods
    } else {
        $psi.EnvironmentVariables.Remove("K8S_MONITOR_MOCK_PODS") | Out-Null
    }
    if ($MockDeleteExit -ne "") {
        $psi.EnvironmentVariables["K8S_MONITOR_MOCK_DELETE_EXIT"] = $MockDeleteExit
    } else {
        $psi.EnvironmentVariables.Remove("K8S_MONITOR_MOCK_DELETE_EXIT") | Out-Null
    }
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
Invoke-Monitor -ScriptArgs @("-Help")
Assert-Equal 0 $script:LastExitCode "Test 1a: -Help exits 0"
Assert-Match $script:LastStdout "Usage" "Test 1b: help shows usage"

# Test 2: invalid namespace (empty)
Invoke-Monitor -ScriptArgs @("-Namespace", "")
Assert-Equal 1 $script:LastExitCode "Test 2: empty namespace exits 1"

# Test 3: invalid namespace (bad chars)
Invoke-Monitor -ScriptArgs @("-Namespace", "Bad!Name")
Assert-Equal 1 $script:LastExitCode "Test 3: bad namespace exits 1"

# Test 4: invalid label (empty)
Invoke-Monitor -ScriptArgs @("-LabelSelector", "")
Assert-Equal 1 $script:LastExitCode "Test 4: empty label exits 1"

# Test 5: invalid threshold (negative)
Invoke-Monitor -ScriptArgs @("-RestartThreshold", "-1")
Assert-Equal 1 $script:LastExitCode "Test 5: negative threshold exits 1"

# Test 6: kubectl missing (no mock) -> exit 1 unless kubectl installed; skip if kubectl present
if (Get-Command kubectl -ErrorAction SilentlyContinue) {
    Write-Host "[SKIP] Test 6: kubectl present, skipping missing test" -ForegroundColor Yellow
} else {
    Invoke-Monitor -ScriptArgs @()
    Assert-Equal 1 $script:LastExitCode "Test 6: kubectl missing exits 1"
}

# Test 7: dry-run exits 0, no deletion
$mockPods = "pod-a|Running|5,`npod-b|Running|1,"
Invoke-Monitor -ScriptArgs @("-DryRun") -MockPods $mockPods
Assert-Equal 0 $script:LastExitCode "Test 7a: dry-run exits 0"
Assert-Match $script:LastStdout "Dry run" "Test 7b: dry-run label"
Assert-Match $script:LastStdout "would delete" "Test 7c: would delete shown"

# Test 8: no pods found -> exit 0
Invoke-Monitor -ScriptArgs @() -MockPods ""
Assert-Equal 0 $script:LastExitCode "Test 8a: no pods exits 0"
Assert-Match $script:LastStdout "No pods found" "Test 8b: no pods message"

# Test 9: healthy (below threshold) -> exit 0
$mockPods = "pod-a|Running|1,`npod-b|Running|2,"
Invoke-Monitor -ScriptArgs @("-RestartThreshold", "3") -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 9a: below threshold exits 0"
Assert-Match $script:LastStdout "kept (below threshold)" "Test 9b: kept message"

# Test 10: threshold exceeded -> delete, exit 0
$mockPods = "pod-a|Running|5,`npod-b|Running|1,"
Invoke-Monitor -ScriptArgs @("-RestartThreshold", "3") -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 10a: delete success exits 0"
Assert-Match $script:LastStdout "-> deleted" "Test 10b: deleted message"
Assert-Match $script:LastStdout "Deleted: 1" "Test 10c: deleted count"

# Test 11: multi-container restart sum (3+2=5 > 3 -> delete)
$mockPods = "pod-a|Running|3,2,"
Invoke-Monitor -ScriptArgs @("-RestartThreshold", "3") -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 11a: multi-container sum exits 0"
Assert-Match $script:LastStdout "-> deleted" "Test 11b: deleted (sum 5 > 3)"

# Test 12: delete failure -> exit 2
$mockPods = "pod-a|Running|5,"
Invoke-Monitor -ScriptArgs @() -MockPods $mockPods -MockDeleteExit "1"
Assert-Equal 2 $script:LastExitCode "Test 12a: delete failure exits 2"
Assert-Match $script:LastStdout "delete FAILED" "Test 12b: failed message"

# Test 13: audit log
$audit = Join-Path $TestSandbox "audit.log"
$mockPods = "pod-a|Running|5,"
Invoke-Monitor -ScriptArgs @("-AuditLog", $audit) -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 13a: audit run exits 0"
Assert-Path $audit "Test 13b: audit file created"
$auditContent = Get-Content -Raw -LiteralPath $audit
Assert-Match $auditContent "outcome=success" "Test 13c: audit outcome success"

# Test 14: audit log dry-run
$audit2 = Join-Path $TestSandbox "audit2.log"
$mockPods = "pod-a|Running|5,"
Invoke-Monitor -ScriptArgs @("-DryRun", "-AuditLog", $audit2) -MockPods $mockPods
Assert-Equal 0 $script:LastExitCode "Test 14a: audit dry-run exits 0"
Assert-Path $audit2 "Test 14b: audit file created on dry-run"
$auditContent2 = Get-Content -Raw -LiteralPath $audit2
Assert-Match $auditContent2 "outcome=dry-run" "Test 14c: audit outcome dry-run"

# Test 15: force flag
$mockPods = "pod-a|Running|5,"
Invoke-Monitor -ScriptArgs @("-Force") -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 15a: force run exits 0"
Assert-Match $script:LastStdout "hard (--force)" "Test 15b: force label"

# Test 16: verbose prints diagnostic
$mockPods = "pod-a|Running|5,"
Invoke-Monitor -ScriptArgs @("-Verbose") -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 16a: verbose exits 0"
Assert-Match $script:LastStdout "Querying pods" "Test 16b: verbose diagnostic"

# Test 17: custom namespace/selector
$mockPods = "pod-a|Running|5,"
Invoke-Monitor -ScriptArgs @("-Namespace", "kube-system", "-LabelSelector", "app=api", "-RestartThreshold", "2") -MockPods $mockPods -MockDeleteExit "0"
Assert-Equal 0 $script:LastExitCode "Test 17: custom flags exit 0"

# Test 18: kubectl get pods failure fails closed with exit 2 (no bogus no-pods)
$kDir = Join-Path $TestSandbox "kube18"; New-Item -ItemType Directory -Path $kDir -Force | Out-Null
if ($env:OS -like "*Windows*" -or $IsWindows) {
    "@echo off`r`necho Error from server (Forbidden) 1>&2`r`nexit /b 1`r`n" | Set-Content (Join-Path $kDir "kubectl.cmd")
} else {
    "#!/bin/sh`necho 'Error from server (Forbidden)' >&2`nexit 1`n" | Set-Content (Join-Path $kDir "kubectl"); & chmod +x (Join-Path $kDir "kubectl")
}
$oldP18 = $env:PATH; $env:PATH = "$kDir$([IO.Path]::PathSeparator)$oldP18"
try {
    Invoke-Monitor -ScriptArgs @("-Json")
    Assert-Equal 2 $script:LastExitCode "Test 18a: kubectl fail exits 2"; Assert-Match $script:LastStderr "Forbidden" "Test 18b: stderr surfaced"
    Assert-Equal $false ($script:LastStdout -like "*no-pods*") "Test 18c: no bogus no-pods"
} finally { $env:PATH = $oldP18 }

# Test 19: -Json emits clean output with no leading blank line
Invoke-Monitor -ScriptArgs @("-Json") -MockPods "pod-a|Running|1,"
Assert-Equal 0 $script:LastExitCode "Test 19a: -Json exits 0"
Assert-Equal $true $script:LastStdout.TrimEnd().StartsWith("{") "Test 19b: no leading blank line"
$p19 = $script:LastStdout | ConvertFrom-Json -ErrorAction Stop
Assert-Equal "success" $p19.outcome "Test 19c: -Json parses cleanly"

# ---------- summary ----------
Write-Host ""
Write-Host "========================================"
Write-Host "Tests Passed: $script:PassedCount" -ForegroundColor Green
Write-Host "Tests Failed: $script:FailedCount" -ForegroundColor Red
Write-Host "========================================"

Remove-Item -Recurse -Force $TestSandbox -ErrorAction SilentlyContinue

if ($script:FailedCount -gt 0) { exit 1 }
exit 0
