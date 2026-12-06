#requires -Version 7.0
[CmdletBinding()]
param(
    [string] $SourceRoot = $PSScriptRoot,
    [Parameter(Mandatory)] [ValidatePattern('^[a-fA-F0-9]{64}$')]
    [string] $ExpectedManifestSha256,
    [string] $SdkRoot,
    [string] $WorkRoot = 'D:\cjgui\work\mixed-form',
    [string] $Gcc,
    [string] $Ar,
    [switch] $NativeOnly,
    [switch] $StagedCodegen,
    [string] $BackendObjectReceipt,
    [ValidateRange(60, 7200)] [int] $TimeoutSeconds = 1800,
    [ValidateRange(1, 16)] [int] $Jobs = 2
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version Latest
$Application = 'cjgui_windows_mixed_form_app'
$ManifestName = 'source-manifest.json'
$MaximumLogBytes = 64MB
$LogBudget = 512MB
$BuildPeak = 2GB

function Get-Sha([string] $Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Write-Json([string] $Path, $Value) {
    $Value | ConvertTo-Json -Depth 12 | Set-Content -Encoding utf8 -LiteralPath $Path
}

function Assert-NoReparse([string] $Path) {
    $item = Get-Item -Force -LiteralPath $Path
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Unexpected reparse point: $Path"
    }
}

function Assert-Source([string] $Root, [switch] $Exact, [string] $Pin = $ExpectedManifestSha256) {
    Assert-NoReparse $Root
    $manifestPath = Join-Path $Root $ManifestName
    Assert-NoReparse $manifestPath
    if ((Get-Sha $manifestPath) -ne $Pin) {
        throw "Source manifest SHA-256 does not match the supplied pin: $manifestPath"
    }
    $manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
    if ($manifest.format -ne 1 -or $manifest.application -ne $Application -or $manifest.sdk -notin @('1.1.3','1.1.5')) {
        throw "Unexpected source manifest format, application or SDK: $manifestPath"
    }
    if ($null -eq $manifest.files -or @($manifest.files).Count -eq 0) {
        throw "Source manifest contains no files: $manifestPath"
    }
    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [void] $expected.Add($ManifestName)
    foreach ($row in $manifest.files) {
        if ($row.path -notmatch '^[A-Za-z0-9_./-]+$' -or $row.path -match '(^|/)\.{1,2}(/|$)' -or
            $row.path.StartsWith('/') -or $row.path.EndsWith('/') -or $row.path.Contains('//') -or
            -not $expected.Add($row.path) -or $row.sha256 -notmatch '^[a-f0-9]{64}$') {
            throw "Invalid source manifest row: $($row.path)"
        }
        $path = Join-Path $Root $row.path
        $file = Get-Item -Force -LiteralPath $path
        if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $file.Length -ne $row.bytes -or (Get-Sha $path) -ne $row.sha256) {
            throw "Frozen input differs from the manifest: $path"
        }
    }
    foreach ($entry in Get-ChildItem -Force -Recurse -LiteralPath $Root) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected reparse point in inputs: $($entry.FullName)"
        }
        if ($entry.PSIsContainer) { continue }
        $relative = [IO.Path]::GetRelativePath($Root, $entry.FullName).Replace('\', '/')
        if ($expected.Contains($relative)) { continue }
        if ($Exact -or $relative -notmatch '^((app|framework(?:/shared_operation_core|/examples/notification_threshold_application)?)/cjpm\.lock|framework/native/lib/libcjgui_internal_renderer\.a)$') {
            throw "Unindexed source input: $($entry.FullName)"
        }
    }
    return $manifest
}

function Get-ApplicationCommand([string] $Name, [string] $ExpectedPath) {
    $ExpectedPath = [IO.Path]::GetFullPath($ExpectedPath)
    $command = Get-Command -Name $Name -CommandType Application | Select-Object -First 1
    if ($null -eq $command -or $command.Source -ne $ExpectedPath) {
        throw "$Name must resolve through the installed SDK at $ExpectedPath"
    }
    return $command.Source
}

function Get-ToolPath([string] $Name) {
    return (Get-Command -Name $Name -CommandType Application | Select-Object -First 1).Source
}

function Get-TreeBytes([string] $Root) {
    [long] $size = 0
    foreach ($file in Get-ChildItem -File -Force -Recurse -LiteralPath $Root) {
        $size += $file.Length
    }
    return $size
}

function Get-CangjieInputs($Manifest) {
    return (($Manifest.files | Where-Object { $_.path.EndsWith('.cj') -or $_.path.EndsWith('/cjpm.toml') } |
        Sort-Object path | ForEach-Object { "$($_.path) $($_.sha256)" }) -join "`n")
}

function Assert-PeX64([string] $Path) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        if ($reader.ReadUInt16() -ne 0x5a4d) { throw "Missing MZ header: $Path" }
        $reader.BaseStream.Position = 0x3c
        $reader.BaseStream.Position = $reader.ReadUInt32()
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected Windows x64 executable: $Path"
        }
    } finally {
        $reader.Dispose()
    }
}

function Invoke-BuildStep([string] $Label, [string] $Executable, [string[]] $Arguments, [string] $Directory,
    [long] $MaximumPrivateBytes = 0) {
    $stdout = Join-Path $RunRoot "$Label.stdout.log"
    $stderr = Join-Path $RunRoot "$Label.stderr.log"
    $step = [ordered] @{
        label = $Label; command = @($Executable) + $Arguments; cwd = $Directory
        stdout = $stdout; stderr = $stderr; exit_code = $null; status = 'starting'
    }
    [void] $Steps.Add($step)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $info = [Diagnostics.ProcessStartInfo]::new($Executable)
    $info.WorkingDirectory = $Directory
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
    $process = $null
    $outFile = $null
    $errFile = $null
    try {
        $outFile = [IO.FileStream]::new($stdout, 'Create', 'Write', 'Read')
        $errFile = [IO.FileStream]::new($stderr, 'Create', 'Write', 'Read')
        $process = [Diagnostics.Process]::Start($info)
        $step.pid = $process.Id
        $step.status = 'running'
        $outTask = $process.StandardOutput.BaseStream.CopyToAsync($outFile)
        $errTask = $process.StandardError.BaseStream.CopyToAsync($errFile)
        while (-not $process.HasExited -or -not $outTask.IsCompleted -or -not $errTask.IsCompleted) {
            if ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                $step.status = 'timed_out'
                throw "Timed out in $Label. See $RunRoot"
            }
            if ($outFile.Length -ge $MaximumLogBytes -or $errFile.Length -ge $MaximumLogBytes -or
                $outFile.Length + $errFile.Length + $script:LogBytes -ge $LogBudget) {
                $step.status = 'log_budget_exceeded'
                throw "Log budget exceeded in $Label. See $RunRoot"
            }
            if ($MaximumPrivateBytes -gt 0 -and -not $process.HasExited) {
                $process.Refresh()
                if ($process.PrivateMemorySize64 -gt $MaximumPrivateBytes -or
                    ([IO.DriveInfo]::new('C:\')).AvailableFreeSpace -lt 20GB) {
                    $step.status = 'resource_limit'
                    throw "Resource limit exceeded in $Label. See $RunRoot"
                }
            }
            Start-Sleep -Milliseconds 100
        }
        [void] $outTask.GetAwaiter().GetResult()
        [void] $errTask.GetAwaiter().GetResult()
        $step.exit_code = $process.ExitCode
        $step.status = if ($process.ExitCode -eq 0) { 'completed' } else { 'failed' }
        if ($outFile.Length -gt $MaximumLogBytes -or $errFile.Length -gt $MaximumLogBytes -or
            $outFile.Length + $errFile.Length + $script:LogBytes -gt $LogBudget) {
            $step.status = 'log_budget_exceeded'
            throw "Log budget exceeded in $Label. See $RunRoot"
        }
        if ($process.ExitCode -ne 0) {
            $script:Result = $process.ExitCode
            throw "$Label exited $($process.ExitCode). See $RunRoot"
        }
    } finally {
        try {
            if ($null -ne $process -and -not $process.HasExited) {
                $process.Kill($true)
                if (-not $process.WaitForExit(5000)) {
                    $step.status = 'process_cleanup_unconfirmed'
                    throw "Unable to retire the owned build process $($process.Id)"
                }
            }
        } finally {
            if ($null -ne $process) { $process.Dispose() }
            if ($null -ne $outFile) { $script:LogBytes += $outFile.Length; $outFile.Dispose() }
            if ($null -ne $errFile) { $script:LogBytes += $errFile.Length; $errFile.Dispose() }
            $step.elapsed_ms = $clock.ElapsedMilliseconds
        }
    }
}

function Build-StagedFramework([string] $Compiler, [string] $Archiver, [string] $Inputs,
    [string] $Scratch, $Record) {
    $frontend = Join-Path $SdkRoot 'bin/cjc-frontend.exe'
    $opt = Join-Path $SdkRoot 'third_party/llvm/bin/opt.exe'
    $llc = Join-Path $SdkRoot 'third_party/llvm/bin/llc.exe'
    foreach ($tool in @($frontend, $opt, $llc)) {
        Assert-PeX64 $tool
        $Record.tools += @{ path = $tool; sha256 = Get-Sha $tool }
    }

    $importRoot = Join-Path $Scratch 'imports'
    $shared = Join-Path $importRoot 'cjgui_shared_operation_core'
    $package = Join-Path $Scratch 'prebuilt/cjgui'
    [void] [IO.Directory]::CreateDirectory($shared)
    [void] [IO.Directory]::CreateDirectory($package)
    Invoke-BuildStep 'framework-import' $Compiler @('-p', (Join-Path $Inputs 'framework/shared_operation_core/src'),
        '--no-sub-pkg', "--output-dir=$shared", '--output-type=staticlib', '-o=libcjgui_shared_operation_core.a') $Inputs
    $raw = Join-Path $Scratch 'cjgui.bc'
    $bitcode = Join-Path $Scratch 'cjgui.opt.bc'
    $obj = Join-Path $Scratch 'cjgui.o'
    $metadata = Join-Path $package 'cjgui.cjo'
    $library = Join-Path $package 'libcjgui.a'
    Invoke-BuildStep 'framework-frontend' $frontend @('-p', (Join-Path $Inputs 'framework/src'),
        "--import-path=$importRoot", '--no-sub-pkg', "--output-dir=$package",
        '--cfg', 'cjgui_ohos_slider_capture=off', '--output-type=staticlib', '-o', 'cjgui.bc') $package
    [IO.File]::Move((Join-Path $package 'cjgui.bc'), $raw)
    Invoke-BuildStep 'framework-opt' $opt @($raw, '-passes=default<O0>', '--cangjie-pipeline', '--only-verify-out',
        '--mtriple=x86_64-w64-mingw32', '-o', $bitcode) $Inputs 7GB
    $bitcodeHash = Get-Sha $bitcode
    $backendFlags = @('--cangjie-pipeline','-disable-debug-info-print','--relocation-model=pic',
        '--frame-pointer=non-leaf','--stack-trace-format=default','-mcpu=generic','-mattr=-avx',
        '--mtriple=x86_64-w64-mingw32','-O1','--time-passes','--filetype=obj')
    $reusedObject = $false
    if ($BackendObjectReceipt) {
        $backend = Get-Content -Raw -LiteralPath $BackendObjectReceipt | ConvertFrom-Json
        $expectedArgs = @($backend.bitcode) + $backendFlags + @('-o', $backend.object.path)
        if ($backend.status -eq 'object_built' -and $backend.exit_code -eq 0 -and
            $backend.compiler_sha256 -eq (Get-Sha $llc) -and $backend.bitcode_sha256 -eq $bitcodeHash -and
            ($backend.args -join "`n") -ceq ($expectedArgs -join "`n") -and
            (Get-Sha $backend.object.path) -eq $backend.object.sha256) {
            Copy-Item -LiteralPath $backend.object.path -Destination $obj
            if ((Get-Sha $obj) -ne $backend.object.sha256) { throw 'Object changed during reuse' }
            $reusedObject = $true
        }
    }
    if (-not $reusedObject) {
        Invoke-BuildStep 'framework-llc' $llc (@($bitcode) + $backendFlags + @('-o', $obj)) $Inputs 7GB
    }
    Invoke-BuildStep 'framework-archive' $Archiver @('rcs', $library, $obj) $Inputs
    Invoke-BuildStep 'framework-archive-members' $Archiver @('t', $library) $Inputs
    if ((Get-Content -Raw (Join-Path $RunRoot 'framework-archive-members.stdout.log')).Trim() -ne 'cjgui.o') {
        throw 'Unexpected framework archive members'
    }
    $Record.framework = [ordered]@{mode='windows_staged_codegen';bitcode_sha256=$bitcodeHash;
        backend_args=$backendFlags;object_sha256=Get-Sha $obj;object_reused=$reusedObject;
        metadata_sha256=Get-Sha $metadata;archive_sha256=Get-Sha $library}
    $app = Join-Path $Scratch 'link-app'
    [void] [IO.Directory]::CreateDirectory($app)
    Copy-Item -Recurse -LiteralPath (Join-Path $Inputs 'app/src') -Destination (Join-Path $app 'src')
    $config = Get-Content -Raw -LiteralPath (Join-Path $Inputs 'app/cjpm.toml')
    $original = 'cjgui = { path = "../framework" }'
    if ([regex]::Matches($config, [regex]::Escape($original)).Count -ne 1) {
        throw 'Unexpected CJGUI source dependency declaration'
    }
    $frameworkPath = (Join-Path $Inputs 'framework').Replace('\','/')
    $config = $config.Replace($original, '').Replace('../framework/', "$frameworkPath/")
    $config += "`n[target.x86_64-w64-mingw32.bin-dependencies.package-option]`ncjgui = `"../prebuilt/cjgui/cjgui.cjo`"`n"
    $appManifest = Join-Path $app 'cjpm.toml'
    Set-Content -LiteralPath $appManifest -Encoding utf8 -Value $config
    Copy-Item -LiteralPath $appManifest -Destination (Join-Path $RunRoot 'app-link-cjpm.toml')
    $Record.framework.link_manifest_sha256 = Get-Sha $appManifest
    return $app
}

if (-not $IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'X64' -or
    -not [Environment]::Is64BitProcess) {
    throw 'Run the physical build in 64-bit PowerShell 7 on Windows x64.'
}

$SourceRoot = [IO.Path]::GetFullPath($SourceRoot).TrimEnd('\')
$WorkRoot = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
if ($WorkRoot -eq $SourceRoot -or $WorkRoot.StartsWith("$SourceRoot\", [StringComparison]::OrdinalIgnoreCase) -or
    $SourceRoot.StartsWith("$WorkRoot\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'SourceRoot and WorkRoot must be independent directories.'
}
$source = Assert-Source $SourceRoot -Exact
if ($StagedCodegen -and ($NativeOnly -or $source.sdk -ne '1.1.5' -or $source.framework_optimization -ne 0)) {
    throw 'Staged code generation requires the 1.1.5 default-optimization Windows source package.'
}
if (-not $SdkRoot) { $SdkRoot = "D:\cangjie\$($source.sdk)\cangjie" }
$SdkRoot = [IO.Path]::GetFullPath($SdkRoot).TrimEnd('\')
$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($WorkRoot))
if ($drive.AvailableFreeSpace -lt (20GB + $BuildPeak)) {
    throw "Insufficient peak build space on $($drive.Name). Need 20 GiB free after an estimated 2 GiB build."
}

[void] [IO.Directory]::CreateDirectory($WorkRoot)
Assert-NoReparse $WorkRoot
$lockPath = Join-Path $WorkRoot '.build.lock'
if (Test-Path -LiteralPath $lockPath) { Assert-NoReparse $lockPath }
$lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
$RunRoot = $null
$scratch = $null
$newInputs = $null
$oldInputs = $null
$retireOldInputs = $false
$Steps = [Collections.Generic.List[object]]::new()
$script:Result = 1
$oldEnvironment = @{ PATH = $env:PATH; TEMP = $env:TEMP; TMP = $env:TMP }
$receipt = Join-Path $WorkRoot 'build-receipt.json'
$record = [ordered] @{
    format = 1; application = $Application; source = $SourceRoot; source_commit = $source.source_commit
    source_mode = $source.source_mode; source_manifest_sha256 = $ExpectedManifestSha256.ToLowerInvariant()
    sdk = $SdkRoot; work = $WorkRoot; steps = $Steps; status = 'starting'; native_only = $NativeOnly.IsPresent
    work_drive_initial_free_bytes = $drive.AvailableFreeSpace
    system_drive_initial_free_bytes = ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:SystemRoot))).AvailableFreeSpace
}

try {
    $owner = Join-Path $WorkRoot 'build-owner.json'
    if (Test-Path -LiteralPath $owner -PathType Leaf) {
        Assert-NoReparse $owner
        $previous = Get-Content -Raw -LiteralPath $owner | ConvertFrom-Json
        if ($previous.format -ne 1 -or $previous.application -ne $Application -or $previous.work -ne $WorkRoot) {
            throw "Unrecognized build output ownership: $WorkRoot"
        }
    } else {
        if (Get-ChildItem -Force -LiteralPath $WorkRoot | Where-Object { $_.Name -ne '.build.lock' }) {
            throw "Nonempty unowned build directory: $WorkRoot"
        }
        Write-Json $owner @{ format = 1; application = $Application; work = $WorkRoot }
    }
    $remainingBudget = 10GB - (Get-TreeBytes $WorkRoot)
    if ($remainingBudget -lt $BuildPeak) {
        throw "Build may exceed the 10 GiB owned output budget: $WorkRoot"
    }
    $logs = Join-Path $WorkRoot 'logs'
    [void] [IO.Directory]::CreateDirectory($logs)
    Assert-NoReparse $logs
    $script:LogBytes = Get-TreeBytes $logs
    if ($script:LogBytes -ge $LogBudget) {
        throw "Build log budget reached. Retain required evidence and retire old owned logs under $logs."
    }
    $runId = '{0:yyyyMMddTHHmmssZ}-{1}' -f [DateTime]::UtcNow, [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $RunRoot = Join-Path $logs $runId
    [void] [IO.Directory]::CreateDirectory($RunRoot)
    Copy-Item -LiteralPath (Join-Path $SourceRoot $ManifestName) -Destination (Join-Path $RunRoot $ManifestName)
    $scratch = Join-Path $WorkRoot "scratch-$runId"
    [void] [IO.Directory]::CreateDirectory($scratch)
    if (Test-Path -LiteralPath $receipt) { Remove-Item -LiteralPath $receipt -Force }

    $gccPath = Get-ToolPath $(if ($Gcc) { $Gcc } else { 'gcc.exe' })
    $arPath = Get-ToolPath $(if ($Ar) { $Ar } else { $gccPath -replace 'gcc\.exe$', 'ar.exe' })
    $record.tools = @(@($gccPath, $arPath) | ForEach-Object { @{ path = $_; sha256 = Get-Sha $_ } })
    foreach ($tool in $record.tools) { Assert-PeX64 $tool.path }
    $env:PATH = "$(Split-Path -Parent $gccPath);$env:PATH"
    $env:TEMP = $scratch
    $env:TMP = $scratch

    Invoke-BuildStep 'gcc-target' $gccPath @('-dumpmachine') $WorkRoot
    Invoke-BuildStep 'gcc-version' $gccPath @('--version') $WorkRoot
    Invoke-BuildStep 'ar-version' $arPath @('--version') $WorkRoot
    if ((Get-Content -Raw -LiteralPath (Join-Path $RunRoot 'gcc-target.stdout.log')) -notmatch '^x86_64.*(?:mingw|windows)') {
        throw 'C toolchain does not target x86_64 Windows.'
    }

    $inputs = Join-Path $WorkRoot 'inputs'
    $target = Join-Path $WorkRoot 'target'
    $priorLock = Join-Path $inputs $ManifestName
    $priorSource = $null
    $priorPin = $null
    $priorFiles = @{}
    if (Test-Path -LiteralPath $priorLock -PathType Leaf) {
        $priorPin = Get-Sha $priorLock
        $priorSource = Assert-Source $inputs -Pin $priorPin
        foreach ($row in $priorSource.files) { $priorFiles[$row.path] = $row }
    }
    if ((Test-Path -LiteralPath $priorLock -PathType Leaf) -and (Get-Sha $priorLock) -eq $ExpectedManifestSha256) {
        [void] (Assert-Source $inputs)
    } else {
        $newInputs = Join-Path $WorkRoot "inputs-$runId"
        [void] [IO.Directory]::CreateDirectory($newInputs)
        foreach ($path in @($source.files.path) + $ManifestName) {
            $destination = Join-Path $newInputs $path
            [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $destination))
            Copy-Item -LiteralPath (Join-Path $SourceRoot $path) -Destination $destination
            if ($priorFiles.ContainsKey($path)) {
                $newRow = $source.files | Where-Object { $_.path -eq $path }
                if ($newRow.sha256 -eq $priorFiles[$path].sha256) {
                    (Get-Item -LiteralPath $destination).LastWriteTimeUtc =
                        (Get-Item -LiteralPath (Join-Path $inputs $path)).LastWriteTimeUtc
                }
            }
        }
        [void] (Assert-Source $newInputs -Exact)
        if (Test-Path -LiteralPath $inputs) {
            Assert-NoReparse $inputs
            if (-not (Test-Path -LiteralPath $priorLock -PathType Leaf)) { throw "Unowned inputs directory: $inputs" }
            [void] (Assert-Source $inputs -Pin (Get-Sha $priorLock))
            $oldInputs = Join-Path $WorkRoot "previous-$runId"
            Move-Item -LiteralPath $inputs -Destination $oldInputs
        }
        try {
            Move-Item -LiteralPath $newInputs -Destination $inputs
            $retireOldInputs = $true
        } catch {
            if ($oldInputs) { Move-Item -LiteralPath $oldInputs -Destination $inputs; $oldInputs = $null }
            throw
        }
        $newInputs = $null
    }
    $nativeSrc = Join-Path $inputs 'native/src'
    $nativeInclude = Join-Path $inputs 'native/include'
    $nativeLib = Join-Path $inputs 'framework/native/lib'
    [void] [IO.Directory]::CreateDirectory($nativeLib)
    $nativeManifest = @($source.files | Where-Object { $_.path.StartsWith('native/src/') })
    foreach ($row in $nativeManifest) {
        if ($row.path -notmatch '^native/src/[A-Za-z0-9_.-]+$') {
            throw "Nested or invalid native source path in the certified manifest: $($row.path)"
        }
    }
    $nativeUnits = @($nativeManifest | Where-Object { $_.path.EndsWith('.c') } |
        ForEach-Object { $_.path.Substring('native/src/'.Length) } | Sort-Object)
    if ($nativeUnits.Count -eq 0) {
        throw 'The certified source manifest contains no top-level native/src C units.'
    }
    if (@($nativeUnits | Select-Object -Unique).Count -ne $nativeUnits.Count) {
        throw 'The certified source manifest contains duplicate native source unit names.'
    }
    if (-not (Test-Path -LiteralPath $nativeSrc -PathType Container)) {
        throw "Native source directory is absent: $nativeSrc"
    }
    $nestedNative = @(Get-ChildItem -Directory -Force -LiteralPath $nativeSrc)
    if ($nestedNative.Count -ne 0) {
        throw "Nested native source directory is not supported: $($nestedNative[0].FullName)"
    }
    $nativeFiles = @(Get-ChildItem -File -Force -LiteralPath $nativeSrc | ForEach-Object { $_.Name } | Sort-Object)
    $nativeManifestNames = @($nativeManifest | ForEach-Object {
        $_.path.Substring('native/src/'.Length) } | Sort-Object)
    if (($nativeFiles -join "`n") -ne ($nativeManifestNames -join "`n")) {
        throw "Native source directory does not match the certified manifest: $nativeSrc"
    }
    $objects = foreach ($unit in $nativeUnits) {
        $baseName = [IO.Path]::GetFileNameWithoutExtension($unit)
        $object = Join-Path $scratch "$baseName.o"
        Invoke-BuildStep "cc-$baseName" $gccPath @('-std=c11', '-O2', '-D_WIN32_WINNT=0x0A00',
            '-I', $nativeInclude, '-c', (Join-Path $nativeSrc $unit), '-o', $object) $inputs
        $object
    }
    $archive = Join-Path $nativeLib 'libcjgui_internal_renderer.a'
    $freshArchive = Join-Path $scratch 'libcjgui_internal_renderer.a'
    Invoke-BuildStep 'archive' $arPath (@('rcs', $freshArchive) + $objects) $inputs
    Invoke-BuildStep 'archive-members' $arPath @('t', $freshArchive) $inputs
    $members = @(Get-Content -LiteralPath (Join-Path $RunRoot 'archive-members.stdout.log'))
    $wantedMembers = @($objects | ForEach-Object { [IO.Path]::GetFileName($_) })
    if (($members -join ',') -ne ($wantedMembers -join ',')) { throw 'Unexpected native archive members.' }
    [IO.File]::Move($freshArchive, $archive, $true)
    $record.native_units = @($nativeUnits)
    $record.native_archive = @{ path = $archive; sha256 = Get-Sha $archive; members = $members }
    if ($NativeOnly) {
        $record.status = 'native_built'
    } else {
        $cjc = Get-ApplicationCommand 'cjc.exe' (Join-Path $SdkRoot 'bin/cjc.exe')
        $cjpm = Get-ApplicationCommand 'cjpm.exe' (Join-Path $SdkRoot 'tools/bin/cjpm.exe')
        $record.tools += @(@($cjc, $cjpm) | ForEach-Object { @{ path = $_; sha256 = Get-Sha $_ } })
        Assert-PeX64 $cjc
        Assert-PeX64 $cjpm
        Invoke-BuildStep 'cjc-version' $cjc @('-v') $WorkRoot
        Invoke-BuildStep 'cjpm-version' $cjpm @('--version') $WorkRoot
        foreach ($label in @('cjc-version', 'cjpm-version')) {
            $version = (Get-Content -Raw -LiteralPath (Join-Path $RunRoot "$label.stdout.log")) +
                (Get-Content -Raw -LiteralPath (Join-Path $RunRoot "$label.stderr.log"))
            $versionPattern = '(?<!\d)' + [regex]::Escape($source.sdk) + '(?!\d)'
            if ($version -notmatch $versionPattern) { throw "Expected $($source.sdk) from $label." }
        }
        $toolIdentity = ($record.tools | ForEach-Object { "$($_.path) $($_.sha256)" }) -join "`n"
        $cangjieTools = ($record.tools | Where-Object { $_.path -eq $cjc -or $_.path -eq $cjpm } |
            ForEach-Object { "$($_.path) $($_.sha256)" }) -join "`n"
        $buildKey = "cangjie-inputs-v2`n$cangjieTools`n$(Get-CangjieInputs $source)"
        if ($StagedCodegen) { $buildKey = "windows-staged-codegen-v1`n$buildKey" }
        $targetKey = Join-Path $WorkRoot 'target-input.txt'
        $binary = Join-Path $target 'release/bin/main.exe'
        if (Test-Path -LiteralPath $target) {
            Assert-NoReparse $target
            if (Get-Process -Name main -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $binary }) {
                throw "Close the running build output before reusing its target: $binary"
            }
            if (-not (Test-Path -LiteralPath $targetKey -PathType Leaf)) { throw "Unowned target directory: $target" }
            Assert-NoReparse $targetKey
            $oldKey = (Get-Content -Raw -LiteralPath $targetKey).TrimEnd()
            $sameLegacyInputs = $null -ne $priorSource -and $oldKey -eq "$priorPin`n$toolIdentity" -and
                (Get-CangjieInputs $priorSource) -eq (Get-CangjieInputs $source)
            if ($oldKey -ne $buildKey -and -not $sameLegacyInputs) {
                Remove-Item -Recurse -Force -LiteralPath $target
            }
            $record.reused_cangjie_target = $oldKey -eq $buildKey -or $sameLegacyInputs
        }
        if (Test-Path -LiteralPath $binary) { Remove-Item -Force -LiteralPath $binary }
        Set-Content -Encoding utf8 -LiteralPath $targetKey -Value $buildKey
        $appDirectory = Join-Path $inputs 'app'
        if ($StagedCodegen) { $appDirectory = Build-StagedFramework $cjc $arPath $inputs $scratch $record }
        Invoke-BuildStep 'cjpm-build' $cjpm @('build', '--skip-script', '--target-dir', $target, '-j', "$Jobs", '-V') $appDirectory
        Assert-PeX64 $binary
        $record.executable = @{ path = $binary; sha256 = Get-Sha $binary; bytes = (Get-Item -LiteralPath $binary).Length }
        if ($StagedCodegen) {
            $prebuilt = Join-Path $WorkRoot 'prebuilt'
            if (Test-Path -LiteralPath $prebuilt) {
                Assert-NoReparse $prebuilt
                $prior = Join-Path $prebuilt 'identity.json'
                if (-not (Test-Path -LiteralPath $prior -PathType Leaf)) { throw 'Unowned prebuilt directory' }
                $priorRecord = Get-Content -Raw -LiteralPath $prior | ConvertFrom-Json
                if ($priorRecord.application -ne $Application) { throw 'Unrecognized prebuilt owner' }
                $previousPrebuilt = Join-Path $WorkRoot "prebuilt-previous-$runId"
                Move-Item -LiteralPath $prebuilt -Destination $previousPrebuilt
            } else { $previousPrebuilt = $null }
            $freshPrebuilt = Join-Path $scratch 'prebuilt'
            $record.framework.archive = Join-Path $prebuilt 'cjgui/libcjgui.a'
            $record.framework.metadata = Join-Path $prebuilt 'cjgui/cjgui.cjo'
            Write-Json (Join-Path $freshPrebuilt 'identity.json') @{ application=$Application; framework=$record.framework }
            try { Move-Item -LiteralPath $freshPrebuilt -Destination $prebuilt }
            catch {
                if ($previousPrebuilt -and -not (Test-Path -LiteralPath $prebuilt)) {
                    Move-Item -LiteralPath $previousPrebuilt -Destination $prebuilt
                }
                throw
            }
            if ($previousPrebuilt) { Remove-Item -Recurse -Force -LiteralPath $previousPrebuilt }
        }
        $record.status = 'built'
    }
    [void] (Assert-Source $SourceRoot -Exact)
    [void] (Assert-Source $inputs)
    $script:Result = 0
} catch {
    $record.status = 'failed'
    $record.error = $_.Exception.Message
    [Console]::Error.WriteLine($record.error)
} finally {
    try {
        $obsoleteInputs = if ($retireOldInputs) { $oldInputs } else { $null }
        if ($oldInputs -and -not $retireOldInputs) { $record.retained_recovery_inputs = $oldInputs }
        foreach ($owned in @($scratch, $newInputs, $obsoleteInputs)) {
            if ($owned -and (Test-Path -LiteralPath $owned)) {
                Assert-NoReparse $owned
                Remove-Item -Recurse -Force -LiteralPath $owned
            }
        }
        $record.work_drive_final_free_bytes = $drive.AvailableFreeSpace
        $record.system_drive_final_free_bytes = ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:SystemRoot))).AvailableFreeSpace
        $record.owned_output_bytes = Get-TreeBytes $WorkRoot
        $record.exit_code = $script:Result
        if ($RunRoot) { Write-Json (Join-Path $RunRoot 'build-result.json') $record }
        if ($script:Result -eq 0 -and -not $NativeOnly) { Write-Json $receipt $record }
    } finally {
        $env:PATH = $oldEnvironment.PATH
        $env:TEMP = $oldEnvironment.TEMP
        $env:TMP = $oldEnvironment.TMP
        $lock.Dispose()
    }
}

if ($RunRoot) { Write-Output "BUILD_RESULT $(Join-Path $RunRoot 'build-result.json')" }
if ($script:Result -eq 0 -and -not $NativeOnly) { Write-Output "BUILD_RECEIPT $receipt" }
exit $script:Result
