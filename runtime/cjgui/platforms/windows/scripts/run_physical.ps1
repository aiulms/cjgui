#requires -Version 7.0
[CmdletBinding()]
param(
    [string] $WorkRoot = 'D:\cjgui\work\mixed-form',
    [string] $EvidenceRoot = 'D:\cjgui\evidence\physical-20261111',
    [ValidatePattern('^[a-zA-Z0-9_-]+$')] [string] $RunName = 'normal',
    [switch] $TraceTiming,
    [ValidateRange(30,3600)] [int] $MaximumSeconds = 1800
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$receipt=Get-Content -Raw -LiteralPath (Join-Path $WorkRoot 'build-receipt.json') | ConvertFrom-Json
$exe=$receipt.executable.path
if($receipt.status -ne 'built' -or $receipt.exit_code -ne 0 -or
   (Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant() -ne $receipt.executable.sha256){throw 'Unverified executable'}
if(Get-Process -Name main -ErrorAction SilentlyContinue | Where-Object {$_.Path -eq $exe}){throw 'Owned application is already running'}
$run=Join-Path $EvidenceRoot $RunName
if(Test-Path -LiteralPath $run){throw 'Run evidence already exists; choose a new RunName'}
[void][IO.Directory]::CreateDirectory($run)
$privateRoot='D:\cjgui\tmp\physical-20261111'
[void][IO.Directory]::CreateDirectory($privateRoot)
if((Get-Item -LiteralPath $privateRoot).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Private TEMP root is a reparse point'}
$privateTemp=Join-Path $privateRoot "$RunName-$PID"
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User
$acl=[Security.AccessControl.DirectorySecurity]::new()
$acl.SetOwner($sid)
$acl.SetAccessRuleProtection($true,$false)
foreach($identity in @($sid,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'),[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))){
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
}
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class CjguiRunWindow {
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
  [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr process, uint kind);
}
'@
$info=[Diagnostics.ProcessStartInfo]::new($exe)
$info.WorkingDirectory=Split-Path $exe
$info.UseShellExecute=$false
$info.RedirectStandardOutput=$true
$info.RedirectStandardError=$true
$info.Environment['TEMP']=$privateTemp
$info.Environment['TMP']=$privateTemp
if($TraceTiming){$info.Environment['CJGUI_WINDOWS_TRACE_TIMING']='1'}
else{[void]$info.Environment.Remove('CJGUI_WINDOWS_TRACE_TIMING')}
$stdout=[IO.FileStream]::new((Join-Path $run 'stdout.log'),'Create','Write','Read')
$stderr=[IO.FileStream]::new((Join-Path $run 'stderr.log'),'Create','Write','Read')
$samples=[IO.StreamWriter]::new((Join-Path $run 'resources.jsonl'),$false)
$clock=[Diagnostics.Stopwatch]::StartNew()
$record=[ordered]@{format=1;source_manifest_sha256=$receipt.source_manifest_sha256;executable=$receipt.executable;
  qpc_frequency=[Diagnostics.Stopwatch]::Frequency;started_utc=[DateTime]::UtcNow.ToString('o');
  entry='normal ProcessStartInfo; inherited SDK environment; process-scoped private TEMP and timing diagnostics';
  trace_timing=$TraceTiming.IsPresent;forced=$false;first_window_ms=$null;ready_observed_ms=$null;
  runner_pid=$PID;private_temp=$privateTemp;private_temp_retired=$false}
$process=$null
$runnerExit=1
$tempCreated=$false
try {
    [void](New-Item -ItemType Directory -Path $privateTemp)
    $tempCreated=$true
    Set-Acl -LiteralPath $privateTemp -AclObject $acl
    $clock.Restart()
    $process=[Diagnostics.Process]::Start($info)
    $record.pid=$process.Id
    $record.session_id=$process.SessionId
    $record | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 (Join-Path $run 'launch.json')
    $outTask=$process.StandardOutput.BaseStream.CopyToAsync($stdout)
    $errTask=$process.StandardError.BaseStream.CopyToAsync($stderr)
    while(-not $process.HasExited){
        $process.Refresh()
        $hwnd=$process.MainWindowHandle
        if($hwnd -ne 0 -and $null -eq $record.first_window_ms){
            $record.first_window_ms=$clock.Elapsed.TotalMilliseconds
            $record.hwnd=$hwnd.ToInt64()
            $record.dpi=[CjguiRunWindow]::GetDpiForWindow($hwnd)
        }
        if($null -eq $record.ready_observed_ms -and $stdout.Length -gt 0){
            $stdout.Flush()
            if((Get-Content -Raw (Join-Path $run 'stdout.log')) -match 'CJGUI_MIXED_READY'){$record.ready_observed_ms=$clock.Elapsed.TotalMilliseconds}
        }
        $sample=@{elapsed_ms=$clock.Elapsed.TotalMilliseconds;cpu_ms=$process.TotalProcessorTime.TotalMilliseconds;
            working_set=$process.WorkingSet64;private_bytes=$process.PrivateMemorySize64;threads=$process.Threads.Count;
            handles=$process.HandleCount;gdi=[CjguiRunWindow]::GetGuiResources($process.Handle,0);
            user=[CjguiRunWindow]::GetGuiResources($process.Handle,1)}
        $samples.WriteLine(($sample | ConvertTo-Json -Compress))
        $samples.Flush()
        # Flush the redirected stdout/stderr every sample: otherwise a running
        # session's progress lines sit in the FileStream buffer until it fills.
        $stdout.Flush()
        $stderr.Flush()
        if($clock.Elapsed.TotalSeconds -ge $MaximumSeconds -or $stdout.Length -gt 64MB -or $stderr.Length -gt 64MB){
            $record.forced=$true
            [void]$process.CloseMainWindow()
            if(-not $process.WaitForExit(5000)){$process.Kill($true)}
            break
        }
        Start-Sleep -Milliseconds 250
    }
    $process.WaitForExit()
    [void]$outTask.GetAwaiter().GetResult()
    [void]$errTask.GetAwaiter().GetResult()
    $record.exit_code=$process.ExitCode
    $runnerExit=if($record.forced){124}else{$process.ExitCode}
} catch {
    $record.error=$_.Exception.Message
    [Console]::Error.WriteLine($record.error)
} finally {
    if($null -ne $process -and -not $process.HasExited){
        $record.forced=$true
        [void]$process.CloseMainWindow()
        if(-not $process.WaitForExit(5000)){$process.Kill($true);$process.WaitForExit()}
    }
    $record.elapsed_ms=$clock.Elapsed.TotalMilliseconds
    $record.finished_utc=[DateTime]::UtcNow.ToString('o')
    if($tempCreated){
        try {
            $entries=@(Get-Item -LiteralPath $privateTemp)+@(Get-ChildItem -LiteralPath $privateTemp -Force -Recurse)
            if($entries | Where-Object {$_.Attributes -band [IO.FileAttributes]::ReparsePoint}){
                throw 'Unexpected reparse point in private TEMP; retained for inspection'
            }
            Remove-Item -LiteralPath $privateTemp -Recurse -Force
            $record.private_temp_retired=$true
        } catch {
            $record.cleanup_error=$_.Exception.Message
            if($runnerExit -eq 0){$runnerExit=1}
        }
    }
    $record.runner_exit_code=$runnerExit
    $samples.Dispose();$stdout.Dispose();$stderr.Dispose()
    if($null -ne $process){$process.Dispose()}
    $record | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 (Join-Path $run 'run-result.json')
}
exit $runnerExit
