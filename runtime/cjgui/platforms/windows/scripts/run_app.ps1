#requires -Version 7.0
<#
.SYNOPSIS
  Launch one verified CJGUI Windows application build and record a bounded run.

.DESCRIPTION
  Runs the executable published by `build_app.ps1` after re-verifying the
  receipt, the executable hash and the application/SDK identity. Each run gets a
  fresh evidence directory (stdout/stderr, resources, launch and result JSON) and
  a private process-scoped TEMP directory that is retired afterwards. The child
  receives CJGUI_APP_ROOT (the application root) next to the working directory
  and arguments recorded in cjgui-app.json.

  The normal interactive desktop runs this directly. A remote session may start
  the same command through the existing desktop bridge; that does not change the
  program's own entry.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $AppRoot,
    [string] $WorkRoot,
    [string] $EvidenceRoot,
    [ValidatePattern('^[a-zA-Z0-9_-]+$')] [string] $RunName = 'run',
    [switch] $TraceTiming,
    [ValidateRange(10, 3600)] [int] $MaximumSeconds = 900
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version Latest

function Get-Sha([string] $Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

$AppRoot = [IO.Path]::GetFullPath($AppRoot).TrimEnd('\')
if (-not $WorkRoot) { $WorkRoot = Join-Path $AppRoot '.cjgui/windows' }
$WorkRoot = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
if (-not $EvidenceRoot) { $EvidenceRoot = Join-Path $AppRoot '.cjgui/evidence' }
$receiptPath = Join-Path $WorkRoot 'build-receipt.json'
if (-not (Test-Path -LiteralPath $receiptPath -PathType Leaf)) {
    throw "No verified build receipt: $receiptPath. Run build_app.ps1 first."
}
$receipt = Get-Content -Raw -LiteralPath $receiptPath | ConvertFrom-Json
if ($receipt.status -ne 'built' -or $receipt.exit_code -ne 0) {
    throw "The last build is not a verified success: $receiptPath. Run build_app.ps1 first."
}
$manifestPath = Join-Path $AppRoot 'cjgui-app.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw "Not a CJGUI application: $(Join-Path $AppRoot 'cjgui-app.json')" }
$app = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
if ($receipt.sdk_manifest_sha256 -ne $app.sdkManifestSha256) {
    throw 'The published build does not match the SDK pinned by the application manifest; rebuild first.'
}
foreach ($candidate in @($receipt.published.executable, $receipt.executable.path)) {
    if (-not $candidate) { continue }
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { throw "Published executable is missing: $candidate" }
    if ((Get-Sha $candidate) -ne $receipt.executable.sha256) { throw "Published executable changed: $candidate" }
}
$exe = $receipt.published.executable
if (-not $exe) { throw 'The build receipt has no published executable.' }
if (Get-Process -Name main -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }) {
    throw 'This application build is already running; close it before starting another run.'
}
$run = Join-Path $EvidenceRoot $RunName
if (Test-Path -LiteralPath $run) { throw "Run evidence already exists; choose a new -RunName: $run" }
[void] [IO.Directory]::CreateDirectory($run)
$privateRoot = Join-Path $WorkRoot 'tmp'
[void] [IO.Directory]::CreateDirectory($privateRoot)
if ((Get-Item -LiteralPath $privateRoot).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw "Private TEMP root is a reparse point: $privateRoot"
}
$privateTemp = Join-Path $privateRoot "$RunName-$PID"
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$acl = [Security.AccessControl.DirectorySecurity]::new()
$acl.SetOwner($sid)
$acl.SetAccessRuleProtection($true, $false)
foreach ($identity in @($sid, [Security.Principal.SecurityIdentifier]::new('S-1-5-18'),
        [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))) {
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity, 'FullControl',
        'ContainerInherit,ObjectInherit', 'None', 'Allow'))
}
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class CjguiRunWindow {
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
  [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr process, uint kind);
}
'@
$readyMarker = if ($app.readyMarker) { [string]$app.readyMarker } else { 'CJGUI_APP_READY' }
$info = [Diagnostics.ProcessStartInfo]::new($exe)
$workingDirectoryMode = if ($app.PSObject.Properties['workingDirectory']) { [string]$app.workingDirectory } else { '' }
$info.WorkingDirectory = if ($workingDirectoryMode -eq 'app') { $AppRoot } else {
    if ($workingDirectoryMode -eq 'resources') { Join-Path $AppRoot 'resources' } else { Split-Path $exe }
}
$applicationArguments = if ($app.PSObject.Properties['arguments']) { @($app.arguments) } else { @() }
foreach ($argument in $applicationArguments) {
    if ($null -eq $argument -or [string]$argument -eq '') { continue }
    [void]$info.ArgumentList.Add([string]$argument)
}
$info.UseShellExecute = $false
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
$info.Environment['TEMP'] = $privateTemp
$info.Environment['TMP'] = $privateTemp
# The public application root. A starter may keep its process working directory
# on a resources folder (cjgui-app.json `workingDirectory`) while its
# configuration, session and documents belong to the application root; it reads
# them through this variable instead of guessing from the working directory.
# Starters that do not use it are unaffected.
$info.Environment['CJGUI_APP_ROOT'] = $AppRoot
if ($TraceTiming) { $info.Environment['CJGUI_WINDOWS_TRACE_TIMING'] = '1' }
else { [void]$info.Environment.Remove('CJGUI_WINDOWS_TRACE_TIMING') }
$stdout = [IO.FileStream]::new((Join-Path $run 'stdout.log'), 'Create', 'Write', 'Read')
$stderr = [IO.FileStream]::new((Join-Path $run 'stderr.log'), 'Create', 'Write', 'Read')
$samples = [IO.StreamWriter]::new((Join-Path $run 'resources.jsonl'), $false)
$clock = [Diagnostics.Stopwatch]::StartNew()
$record = [ordered] @{
    format = 1; app = $AppRoot; sdk_manifest_sha256 = $receipt.sdk_manifest_sha256
    executable = $receipt.executable; published = $receipt.published
    receipt_sha256 = Get-Sha $receiptPath
    qpc_frequency = [Diagnostics.Stopwatch]::Frequency; started_utc = [DateTime]::UtcNow.ToString('o')
    entry = 'normal ProcessStartInfo; inherited environment; process-scoped private TEMP'
    ready_marker = $readyMarker; trace_timing = $TraceTiming.IsPresent; forced = $false
    first_window_ms = $null; ready_observed_ms = $null; runner_pid = $PID
    private_temp = $privateTemp; private_temp_retired = $false
}
$process = $null; $runnerExit = 1; $tempCreated = $false
try {
    [void](New-Item -ItemType Directory -Path $privateTemp)
    $tempCreated = $true
    Set-Acl -LiteralPath $privateTemp -AclObject $acl
    $clock.Restart()
    $process = [Diagnostics.Process]::Start($info)
    $record.pid = $process.Id
    $record.session_id = $process.SessionId
    $record | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 (Join-Path $run 'launch.json')
    $outTask = $process.StandardOutput.BaseStream.CopyToAsync($stdout)
    $errTask = $process.StandardError.BaseStream.CopyToAsync($stderr)
    while (-not $process.HasExited) {
        $process.Refresh()
        $hwnd = $process.MainWindowHandle
        if ($hwnd -ne 0 -and $null -eq $record.first_window_ms) {
            $record.first_window_ms = $clock.Elapsed.TotalMilliseconds
            $record.hwnd = $hwnd.ToInt64()
            $record.dpi = [CjguiRunWindow]::GetDpiForWindow($hwnd)
        }
        if ($null -eq $record.ready_observed_ms -and $stdout.Length -gt 0) {
            $stdout.Flush()
            if ((Get-Content -Raw (Join-Path $run 'stdout.log')) -match [regex]::Escape($readyMarker)) {
                $record.ready_observed_ms = $clock.Elapsed.TotalMilliseconds
            }
        }
        $sample = @{ elapsed_ms = $clock.Elapsed.TotalMilliseconds
            cpu_ms = $process.TotalProcessorTime.TotalMilliseconds
            working_set = $process.WorkingSet64; private_bytes = $process.PrivateMemorySize64
            threads = @($process.Threads).Count; handles = $process.HandleCount
            gdi = [CjguiRunWindow]::GetGuiResources($process.Handle, 0)
            user = [CjguiRunWindow]::GetGuiResources($process.Handle, 1) }
        $samples.WriteLine(($sample | ConvertTo-Json -Compress))
        $samples.Flush()
        # Flush the redirected stdout/stderr every sample: otherwise a running
        # session's progress lines sit in the FileStream buffer until it fills.
        $stdout.Flush()
        $stderr.Flush()
        if ($clock.Elapsed.TotalSeconds -ge $MaximumSeconds -or $stdout.Length -gt 64MB -or $stderr.Length -gt 64MB) {
            $record.forced = $true
            [void]$process.CloseMainWindow()
            if (-not $process.WaitForExit(5000)) { $process.Kill($true) }
            break
        }
        Start-Sleep -Milliseconds 250
    }
    $process.WaitForExit()
    [void]$outTask.GetAwaiter().GetResult()
    [void]$errTask.GetAwaiter().GetResult()
    $record.exit_code = $process.ExitCode
    $runnerExit = if ($record.forced) { 124 } else { $process.ExitCode }
} catch {
    $record.error = $_.Exception.Message
    [Console]::Error.WriteLine($record.error)
} finally {
    if ($null -ne $process -and -not $process.HasExited) {
        $record.forced = $true
        [void]$process.CloseMainWindow()
        if (-not $process.WaitForExit(5000)) { $process.Kill($true); $process.WaitForExit() }
    }
    $record.elapsed_ms = $clock.Elapsed.TotalMilliseconds
    $record.finished_utc = [DateTime]::UtcNow.ToString('o')
    if ($tempCreated) {
        try {
            $entries = @(Get-Item -LiteralPath $privateTemp) +
                @(Get-ChildItem -LiteralPath $privateTemp -Force -Recurse)
            if ($entries | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) {
                throw 'Unexpected reparse point in private TEMP; retained for inspection'
            }
            Remove-Item -LiteralPath $privateTemp -Recurse -Force
            $record.private_temp_retired = $true
        } catch {
            $record.cleanup_error = $_.Exception.Message
            if ($runnerExit -eq 0) { $runnerExit = 1 }
        }
    }
    $record.runner_exit_code = $runnerExit
    $samples.Dispose(); $stdout.Dispose(); $stderr.Dispose()
    if ($null -ne $process) { $process.Dispose() }
    $record | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 (Join-Path $run 'run-result.json')
}
Write-Output "RUN_EVIDENCE $(Join-Path $run 'run-result.json')"
exit $runnerExit
