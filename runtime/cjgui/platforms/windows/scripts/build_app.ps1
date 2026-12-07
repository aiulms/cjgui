#requires -Version 7.0
<#
.SYNOPSIS
  Build one ordinary CJGUI Windows application against a CJGUI development-preview SDK.

.DESCRIPTION
  The application directory is an ordinary project: `cjpm.toml`, `src/`, and a
  `cjgui-app.json` that names the SDK it was created from. Nothing in this
  script is specific to one package name, one directory name or one business
  library; two different packages built through the same SDK share only the SDK
  inputs and their own work directories.

  Verified Windows route (same as the physical delivery): the SDK carries no
  prebuilt objects, so the framework is compiled on the target machine with
  staged codegen (SDK frontend, `opt` at O0, `llc` at O1 with the Cangjie
  pipeline). The framework prebuilt is cached in the application's work
  directory and reused until the SDK manifest or toolchain changes. The
  consumer then runs an ordinary `cjpm build --skip-script`.

  Inputs are pinned twice: the SDK `source-manifest.json` hash recorded in the
  application manifest, and a content hash over exactly the application files
  that are copied. A changed application, SDK, toolchain or staged mode retires
  only the affected derived directory; a failed build never replaces the last
  verified delivery.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $AppRoot,
    [string] $WorkRoot,
    [string] $SdkRoot,
    [string] $Gcc,
    [string] $Ar,
    [switch] $NativeOnly,
    [switch] $NoStagedCodegen,
    [switch] $UpdateSdkPin,
    [switch] $ForceInputs,
    [ValidateRange(60, 7200)] [int] $TimeoutSeconds = 1800,
    [ValidateRange(1, 16)] [int] $Jobs = 2,
    [switch] $KeepScratch
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version Latest
$ManifestName = 'source-manifest.json'
$MaximumLogBytes = 64MB
$LogBudget = 512MB
$BuildPeak = 2GB
$TargetBudget = 10GB
$SkipAppDirectoryNames = @('.cjgui', 'target', '.git', '.vs', '__pycache__', '.cache')

function Get-Sha([string] $Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Get-TextSha([string] $Text) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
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

function Assert-NoReparseChain([string] $Root, [string] $Relative) {
    $parts = $Relative.Split('/')
    $current = $Root
    for ($index = 0; $index -lt $parts.Length - 1; $index++) {
        $current = Join-Path $current $parts[$index]
        Assert-NoReparse $current
    }
}

function Get-TreeBytes([string] $Root) {
    [long] $size = 0
    if (-not (Test-Path -LiteralPath $Root)) { return 0 }
    foreach ($file in Get-ChildItem -File -Force -Recurse -LiteralPath $Root) { $size += $file.Length }
    return $size
}

function Assert-Sdk([string] $Root) {
    Assert-NoReparse $Root
    $manifestPath = Join-Path $Root $ManifestName
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "SDK manifest is missing: $manifestPath"
    }
    Assert-NoReparse $manifestPath
    $manifestSha = Get-Sha $manifestPath
    $manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
    if ($manifest.format -ne 1 -or $manifest.profile -ne 'windows-x64-dev-preview') {
        throw "Unexpected SDK manifest profile or format: $manifestPath"
    }
    if ($null -eq $manifest.files -or @($manifest.files).Count -eq 0) { throw "SDK manifest lists no files: $manifestPath" }
    # The manifest is the sole authority over the SDK tree: every row must be a
    # unique normalized relative POSIX path, and every disk file must be either
    # one of those rows or the manifest itself. Recursive staging compiles what
    # is on disk, so an unlisted native/src/*.c would otherwise enter the
    # archive while the receipt kept citing the certified manifest.
    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [void] $expected.Add($ManifestName)
    $mismatch = @()
    foreach ($row in $manifest.files) {
        $relative = [string] $row.path
        if ($null -eq $row.path -or $relative -notmatch '^[A-Za-z0-9_./-]+$' -or
            $relative -match '(^|/)\.{1,2}(/|$)' -or $relative.StartsWith('/') -or
            $relative.EndsWith('/') -or $relative.Contains('//') -or $relative.Contains('\') -or
            -not $expected.Add($relative) -or $row.sha256 -notmatch '^[a-f0-9]{64}$') {
            throw "Invalid SDK manifest row: $relative"
        }
        $path = Join-Path $Root $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $mismatch += $relative; continue }
        Assert-NoReparse $path
        Assert-NoReparseChain $Root $relative
        if ((Get-Item -LiteralPath $path).Length -ne $row.bytes -or (Get-Sha $path) -ne $row.sha256) {
            $mismatch += $relative
        }
    }
    if ($mismatch.Count -gt 0) {
        throw ("SDK files differ from their manifest ({0} of {1}): {2}" -f $mismatch.Count,
            @($manifest.files).Count, ($mismatch | Select-Object -First 8) -join ', ')
    }
    $unexpected = [Collections.Generic.List[string]]::new()
    foreach ($entry in Get-ChildItem -Force -Recurse -LiteralPath $Root) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected reparse point in the SDK: $($entry.FullName)"
        }
        if ($entry.PSIsContainer) { continue }
        $relative = [IO.Path]::GetRelativePath($Root, $entry.FullName).Replace('\', '/')
        if (-not $expected.Contains($relative)) { $unexpected.Add($relative) }
    }
    if ($unexpected.Count -gt 0) {
        throw ("SDK contains {0} file(s) not listed in {1}: {2}" -f $unexpected.Count, $ManifestName,
            (($unexpected | Sort-Object | Select-Object -First 8) -join ', '))
    }
    # Only the inputs the staged prebuilt actually compiles: Cangjie sources and
    # the three package manifests. Documentation or the Python client changing
    # must not retire an 8-minute framework build.
    $frameworkRows = @($manifest.files | Where-Object {
            ($_.path -like 'framework/*.cj') -or ($_.path -like 'framework/src/*.cj') -or
            $_.path -eq 'framework/cjpm.toml' -or
            $_.path -eq 'framework/shared_operation_core/cjpm.toml' -or
            ($_.path -like 'framework/shared_operation_core/src/*.cj')
        } | Sort-Object path | ForEach-Object { "$($_.path) $($_.sha256)" })
    $frameworkIdentity = Get-TextSha (($frameworkRows -join "`n") + "`nsdk=$($manifest.cangjie_sdk)")
    return @{ sha = $manifestSha; manifest = $manifest; framework_identity = $frameworkIdentity }
}

function Assert-NativeInputs([string] $Inputs, $Manifest) {
    $nativeRoot = Join-Path $Inputs 'native'
    $nativeSrc = Join-Path $Inputs 'native/src'
    $nativeInclude = Join-Path $Inputs 'native/include'
    foreach ($required in @($nativeRoot, $nativeSrc, $nativeInclude)) {
        if (-not (Test-Path -LiteralPath $required -PathType Container)) {
            throw "Staged native input directory is missing: $required"
        }
        Assert-NoReparse $required
    }
    $rows = @($Manifest.files | Where-Object { $_.path.StartsWith('native/') })
    if ($rows.Count -eq 0) { throw "SDK manifest lists no native inputs: $ManifestName" }
    foreach ($row in $rows) {
        if ($row.path -notmatch '^native/(src|include)/[A-Za-z0-9_.-]+$') {
            throw "Nested or invalid native path in the SDK manifest: $($row.path)"
        }
    }
    # Derive the expected staged directory and file sets from the manifest; a
    # reused inputs cache must be as closed as a fresh copy, so a stray
    # `.c`/`.h` or subdirectory left in `$Inputs/native` fails before gcc runs.
    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $expectedDirectories = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $rows) {
        [void] $expected.Add($row.path)
        $parts = $row.path.Split('/')
        $current = 'native'
        for ($index = 1; $index -lt $parts.Length - 1; $index++) {
            $current = "$current/$($parts[$index])"
            [void] $expectedDirectories.Add($current)
        }
    }
    $unexpected = [Collections.Generic.List[string]]::new()
    $unexpectedDirectories = [Collections.Generic.List[string]]::new()
    foreach ($entry in Get-ChildItem -Force -Recurse -LiteralPath $nativeRoot) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected reparse point in staged native inputs: $($entry.FullName)"
        }
        $relative = [IO.Path]::GetRelativePath($Inputs, $entry.FullName).Replace('\', '/')
        if ($entry.PSIsContainer) {
            if (-not $expectedDirectories.Contains($relative)) { $unexpectedDirectories.Add($relative) }
            continue
        }
        if (-not $expected.Contains($relative)) { $unexpected.Add($relative) }
    }
    if ($unexpected.Count -gt 0 -or $unexpectedDirectories.Count -gt 0) {
        throw ("Staged native inputs differ from the SDK manifest: {0} unexpected file(s) [{1}], {2} unexpected director(ies) [{3}]" -f
            $unexpected.Count, (($unexpected | Sort-Object | Select-Object -First 8) -join ', '),
            $unexpectedDirectories.Count,
            (($unexpectedDirectories | Sort-Object | Select-Object -First 8) -join ', '))
    }
    foreach ($row in $rows) {
        $path = Join-Path $Inputs $row.path
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Staged native input is missing: $path"
        }
        Assert-NoReparse $path
        if ((Get-Item -LiteralPath $path).Length -ne $row.bytes -or (Get-Sha $path) -ne $row.sha256) {
            throw "Staged native input differs from the SDK manifest: $path"
        }
    }
    $sources = @($rows | Where-Object { $_.path -match '^native/src/[^/]+\.c$' } |
        ForEach-Object { $_.path.Substring('native/src/'.Length) } | Sort-Object)
    if ($sources.Count -eq 0) { throw "SDK manifest lists no native C sources: $ManifestName" }
    $disk = @(Get-ChildItem -File -Force -LiteralPath $nativeSrc -Filter *.c |
        ForEach-Object { $_.Name } | Sort-Object)
    if (($disk -join "`n") -ne ($sources -join "`n")) {
        throw "Native source units do not match the SDK manifest: $nativeSrc"
    }
    # Compile exactly the manifest-derived sorted list, never an enumeration of
    # whatever happens to sit in the staged cache.
    $units = @(
        foreach ($name in $sources) {
            Get-Item -LiteralPath (Join-Path $nativeSrc $name)
        }
    )
    return $units
}

function Assert-App([string] $Root) {
    Assert-NoReparse $Root
    $manifestPath = Join-Path $Root 'cjgui-app.json'
    $projectPath = Join-Path $Root 'cjpm.toml'
    $sourcePath = Join-Path $Root 'src'
    foreach ($required in @($manifestPath, $projectPath)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Not a CJGUI application: missing $required" }
    }
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) { throw "Application source is missing: $sourcePath" }
    $manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
    if ($manifest.format -ne 1 -or -not $manifest.sdk -or -not $manifest.sdkManifestSha256) {
        throw "Unrecognized application manifest: $manifestPath"
    }
    if ($manifest.sdkManifestSha256 -notmatch '^[a-f0-9]{64}$') {
        throw "Application manifest SDK pin is not a SHA-256: $manifestPath"
    }
    return $manifest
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
    } finally { $reader.Dispose() }
}

function Get-ToolPath([string] $Name, [string] $Hint) {
    $command = Get-Command -Name $Name -CommandType Application | Select-Object -First 1
    if ($null -eq $command) { throw "$Name was not found. $Hint" }
    return $command.Source
}

function Resolve-MingwTool([string] $Explicit, [string] $FileName, [string] $Hint) {
    if ($Explicit) {
        $path = [IO.Path]::GetFullPath($Explicit)
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "C toolchain path does not exist: $path" }
        return $path
    }
    $directory = $env:CJGUI_MINGW_BIN
    if ($directory) {
        $path = Join-Path $directory $FileName
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
        throw "CJGUI_MINGW_BIN is set but has no ${FileName}: $directory"
    }
    $command = Get-Command -Name $FileName -CommandType Application | Select-Object -First 1
    if ($null -eq $command) { throw "$FileName was not found. $Hint" }
    return $command.Source
}

function Get-SdkTool([string] $Root, [string] $Relative) {
    $expected = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
    $name = [IO.Path]::GetFileName($expected)
    $command = Get-Command -Name $name -CommandType Application | Select-Object -First 1
    if ($null -eq $command -or [IO.Path]::GetFullPath($command.Source) -ne $expected) {
        throw ("{0} must resolve through the selected Cangjie SDK at {1}; found {2}. " +
            'Set -SdkRoot or fix PATH.') -f $name, $expected,
            $(if ($null -eq $command) { 'nothing' } else { $command.Source })
    }
    return $command.Source
}

function Get-AppInputList([string] $Root) {
    $rows = [Collections.Generic.List[object]]::new()
    foreach ($entry in Get-ChildItem -Force -Recurse -LiteralPath $Root) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected reparse point in the application: $($entry.FullName)"
        }
        if ($entry.PSIsContainer) { continue }
        $relative = [IO.Path]::GetRelativePath($Root, $entry.FullName).Replace('\', '/')
        $parts = $relative.Split('/')
        $skipped = $false
        foreach ($part in $parts) {
            if ($SkipAppDirectoryNames -contains $part -or ($part.StartsWith('.') -and $part.Length -gt 1)) {
                $skipped = $true
                break
            }
        }
        if ($skipped) { continue }
        if ($relative -match '\.(exe|pdb|ilk|obj|lib)$') { continue }
        $rows.Add([ordered]@{ path = $relative; bytes = $entry.Length; sha256 = Get-Sha $entry.FullName })
    }
    return @($rows | Sort-Object { $_.path })
}

function Get-AppPin($Rows) {
    $text = ($Rows | ForEach-Object { "$($_.path) $($_.sha256)" }) -join "`n"
    return Get-TextSha $text
}

function Invoke-Step([string] $Label, [string] $Executable, [string[]] $Arguments, [string] $Directory,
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
    $process = $null; $outFile = $null; $errFile = $null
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
                throw "Timed out in $Label after $TimeoutSeconds s. See $RunRoot (raise -TimeoutSeconds only for a new measured reason)."
            }
            if ($outFile.Length -ge $MaximumLogBytes -or $errFile.Length -ge $MaximumLogBytes -or
                $outFile.Length + $errFile.Length + $script:LogBytes -ge $LogBudget) {
                $step.status = 'log_budget_exceeded'
                throw "Log budget exceeded in $Label. See $RunRoot."
            }
            if ($MaximumPrivateBytes -gt 0 -and -not $process.HasExited) {
                $process.Refresh()
                if ($process.PrivateMemorySize64 -gt $MaximumPrivateBytes -or
                    ([IO.DriveInfo]::new('C:\')).AvailableFreeSpace -lt 20GB) {
                    $step.status = 'resource_limit'
                    throw "Resource limit exceeded in $Label. See $RunRoot."
                }
            }
            Start-Sleep -Milliseconds 100
        }
        [void] $outTask.GetAwaiter().GetResult()
        [void] $errTask.GetAwaiter().GetResult()
        $step.exit_code = $process.ExitCode
        $step.status = if ($process.ExitCode -eq 0) { 'completed' } else { 'failed' }
        if ($process.ExitCode -ne 0) {
            throw "$Label exited $($process.ExitCode). See $RunRoot."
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

function Copy-FrameworkInputs([string] $Sdk, [string] $Target) {
    foreach ($folder in @('framework', 'native')) {
        $source = Join-Path $Sdk $folder
        $destination = Join-Path $Target $folder
        [void] [IO.Directory]::CreateDirectory($destination)
        foreach ($entry in Get-ChildItem -Force -Recurse -LiteralPath $source) {
            $relative = [IO.Path]::GetRelativePath($source, $entry.FullName)
            $path = Join-Path $destination $relative
            if ($entry.PSIsContainer) { [void] [IO.Directory]::CreateDirectory($path) }
            else {
                [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $path))
                Copy-Item -LiteralPath $entry.FullName -Destination $path
                (Get-Item -LiteralPath $path).LastWriteTimeUtc = $entry.LastWriteTimeUtc
            }
        }
    }
}

function Copy-AppInputs([string] $App, $Rows, [string] $Target) {
    foreach ($row in $Rows) {
        $destination = Join-Path $Target $row.path
        [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $destination))
        Copy-Item -LiteralPath (Join-Path $App $row.path) -Destination $destination
    }
}

function Assert-Inputs([string] $Root, $Identity) {
    $path = Join-Path $Root 'inputs.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
    $record = Get-Content -Raw -LiteralPath $path | ConvertFrom-Json
    if ($record.sdk_manifest_sha256 -ne $Identity.sdk_manifest_sha256 -or $record.app_pin -ne $Identity.app_pin) {
        return $false
    }
    foreach ($row in $record.framework) {
        $file = Join-Path $Root "framework/$($row.path)"
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Sha $file) -ne $row.sha256) { return $false }
    }
    foreach ($row in $record.native) {
        $file = Join-Path $Root "native/$($row.path)"
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Sha $file) -ne $row.sha256) { return $false }
    }
    foreach ($row in $record.app) {
        $file = Join-Path $Root "app/$($row.path)"
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Sha $file) -ne $row.sha256) { return $false }
    }
    return $true
}

function Write-InputsRecord([string] $Root, $Identity, $FrameworkRows, $NativeRows, $AppRows) {
    Write-Json (Join-Path $Root 'inputs.json') ([ordered] @{
        format = 1; sdk_manifest_sha256 = $Identity.sdk_manifest_sha256; app_pin = $Identity.app_pin
        framework = $FrameworkRows; native = $NativeRows; app = $AppRows
    })
}

function Build-FrameworkPrebuilt([string] $Cjc, [string] $Ar, [string] $Inputs, [string] $Scratch, $Record) {
    $frontend = Join-Path $SdkRoot 'bin/cjc-frontend.exe'
    $opt = Join-Path $SdkRoot 'third_party/llvm/bin/opt.exe'
    $llc = Join-Path $SdkRoot 'third_party/llvm/bin/llc.exe'
    foreach ($tool in @($frontend, $opt, $llc)) {
        Assert-PeX64 $tool
        $Record.tools += @{ path = $tool; sha256 = Get-Sha $tool }
    }
    # The prebuilt directory is also the import root: the framework cjo records
    # its dependency on the shared-operation core, so the same directory must
    # hold that package's cjo as well, or a consumer that only links the
    # framework cannot resolve the dependency.
    $prebuiltRoot = Join-Path $Scratch 'prebuilt'
    $shared = Join-Path $prebuiltRoot 'cjgui_shared_operation_core'
    $package = Join-Path $prebuiltRoot 'cjgui'
    [void] [IO.Directory]::CreateDirectory($shared)
    [void] [IO.Directory]::CreateDirectory($package)
    Invoke-Step 'framework-import' $Cjc @('-p', (Join-Path $Inputs 'framework/shared_operation_core/src'),
        '--no-sub-pkg', "--output-dir=$shared", '--output-type=staticlib', '-o=libcjgui_shared_operation_core.a') $Inputs
    $raw = Join-Path $Scratch 'cjgui.bc'
    $bitcode = Join-Path $Scratch 'cjgui.opt.bc'
    $obj = Join-Path $Scratch 'cjgui.o'
    $metadata = Join-Path $package 'cjgui.cjo'
    $library = Join-Path $package 'libcjgui.a'
    Invoke-Step 'framework-frontend' $frontend @('-p', (Join-Path $Inputs 'framework/src'),
        "--import-path=$prebuiltRoot", '--no-sub-pkg', "--output-dir=$package",
        '--cfg', 'cjgui_ohos_slider_capture=off', '--output-type=staticlib', '-o', 'cjgui.bc') $package
    [IO.File]::Move((Join-Path $package 'cjgui.bc'), $raw)
    Invoke-Step 'framework-opt' $opt @($raw, '-passes=default<O0>', '--cangjie-pipeline', '--only-verify-out',
        '--mtriple=x86_64-w64-mingw32', '-o', $bitcode) $Inputs 7GB
    $bitcodeHash = Get-Sha $bitcode
    $backendFlags = @('--cangjie-pipeline', '-disable-debug-info-print', '--relocation-model=pic',
        '--frame-pointer=non-leaf', '--stack-trace-format=default', '-mcpu=generic', '-mattr=-avx',
        '--mtriple=x86_64-w64-mingw32', '-O1', '--time-passes', '--filetype=obj')
    Invoke-Step 'framework-llc' $llc (@($bitcode) + $backendFlags + @('-o', $obj)) $Inputs 7GB
    Invoke-Step 'framework-archive' $Ar @('rcs', $library, $obj) $Inputs
    Invoke-Step 'framework-archive-members' $Ar @('t', $library) $Inputs
    if ((Get-Content -Raw (Join-Path $RunRoot 'framework-archive-members.stdout.log')).Trim() -ne 'cjgui.o') {
        throw 'Unexpected framework archive members.'
    }
    $Record.framework = [ordered] @{ mode = 'windows_staged_codegen'; bitcode_sha256 = $bitcodeHash;
        backend_args = $backendFlags; object_sha256 = Get-Sha $obj
        metadata_sha256 = Get-Sha $metadata; archive_sha256 = Get-Sha $library }
    return $package
}

function New-LinkApp([string] $Inputs, [string] $Scratch, [string] $PrebuiltDirectory, $Record) {
    $app = Join-Path $Scratch 'link-app'
    [void] [IO.Directory]::CreateDirectory($app)
    Copy-Item -Recurse -LiteralPath (Join-Path $Inputs 'app/src') -Destination (Join-Path $app 'src')
    foreach ($extra in @('client.py', 'README.md', 'AGENTS.md', 'domain')) {
        $source = Join-Path $Inputs "app/$extra"
        if (Test-Path -LiteralPath $source) {
            Copy-Item -Recurse -LiteralPath $source -Destination (Join-Path $app $extra)
        }
    }
    $config = Get-Content -Raw -LiteralPath (Join-Path $Inputs 'app/cjpm.toml')
    # A path dependency would be compiled from source and ignore the prebuilt
    # package; the verified route removes it and lets package-option provide
    # `cjgui` from the staged prebuilt cjo.
    $cjguiLine = '(?m)^[ \t]*cjgui[ \t]*=[ \t]*\{[^}\r\n]*\}[ \t]*\r?\n?'
    if ([regex]::Matches($config, $cjguiLine).Count -ne 1) {
        throw 'Expected exactly one cjgui path dependency in the application cjpm.toml.'
    }
    $config = [regex]::Replace($config, $cjguiLine, '')
    $rewrites = @(
        @{ pattern = '(?m)^(\s*cjgui_shared_operation_core\s*=\s*\{\s*path\s*=\s*")[^"]*(")';
           path = (Join-Path $Inputs 'framework/shared_operation_core') },
        @{ pattern = '(?m)^(\s*cjgui_rule_set_application\s*=\s*\{\s*path\s*=\s*")[^"]*(")';
           path = (Join-Path $Inputs 'framework/rule_set_application') },
        @{ pattern = '(?m)^(\s*cjgui_internal_renderer\s*=\s*\{\s*path\s*=\s*")[^"]*(")';
           path = (Join-Path $Inputs 'framework/native/lib') }
    )
    foreach ($rewrite in $rewrites) {
        $matches = [regex]::Matches($config, $rewrite.pattern)
        if ($matches.Count -gt 1) { throw "Ambiguous application dependency declaration: $($rewrite.pattern)" }
        if ($matches.Count -eq 0) { continue }
        $replacement = [IO.Path]::GetFullPath($rewrite.path).Replace('\', '/')
        $config = [regex]::Replace($config, $rewrite.pattern, {
            param($match)
            $match.Groups[1].Value + $replacement + $match.Groups[2].Value
        })
    }
    # The framework prebuilt is linked as a prebuilt package; its dependency on
    # the shared-operation core is satisfied by the same staged directory, and
    # the consumer link line names that archive explicitly so a consumer that
    # never imports the core symbols still resolves them.
    $coreLink = ("-L {0} -lcjgui_shared_operation_core" -f `
        ((Join-Path $PrebuiltDirectory 'cjgui_shared_operation_core').Replace('\', '/')))
    $linkMatch = [regex]::Match($config, '(?m)^link-option\s*=\s*"([^"]*)"')
    if ($linkMatch.Success) {
        $config = $config.Replace($linkMatch.Groups[0].Value,
            ('link-option = "' + $linkMatch.Groups[1].Value + ' ' + $coreLink + '"'))
    } else {
        $config = $config + "`nlink-option = `"$coreLink`"`n"
    }
    $config += "`n[target.x86_64-w64-mingw32.bin-dependencies.package-option]`ncjgui = `"../prebuilt/cjgui/cjgui.cjo`"`n"
    $appManifest = Join-Path $app 'cjpm.toml'
    Set-Content -LiteralPath $appManifest -Encoding utf8 -Value $config
    Copy-Item -LiteralPath $appManifest -Destination (Join-Path $RunRoot 'app-link-cjpm.toml')
    $Record.framework.link_manifest_sha256 = Get-Sha $appManifest
    return $app
}

# ---------------------------------------------------------------- main -------
if (-not $IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'X64' -or
    -not [Environment]::Is64BitProcess) {
    throw 'Run the Windows application build in 64-bit PowerShell 7 on Windows x64.'
}
$AppRoot = [IO.Path]::GetFullPath($AppRoot).TrimEnd('\')
$app = Assert-App $AppRoot
if (-not $WorkRoot) { $WorkRoot = Join-Path $AppRoot '.cjgui/windows' }
$WorkRoot = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
if ($WorkRoot -eq $AppRoot) { throw 'WorkRoot cannot be the application root itself.' }
$sdkPath = if ([IO.Path]::IsPathRooted($app.sdk)) { $app.sdk } else { Join-Path $AppRoot $app.sdk }
if (-not (Test-Path -LiteralPath $sdkPath -PathType Container)) {
    throw "Application manifest names a missing SDK: $($app.sdk) (resolved to $sdkPath)"
}
$sdk = Assert-Sdk ([IO.Path]::GetFullPath($sdkPath).TrimEnd('\'))
$versionPath = Join-Path $sdkPath 'VERSION.json'
if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) { throw "SDK VERSION.json is missing: $versionPath" }
$version = Get-Content -Raw -LiteralPath $versionPath | ConvertFrom-Json
if ($sdk.sha -ne $app.sdkManifestSha256) {
    if (-not $UpdateSdkPin) {
        throw ("The application was created from SDK manifest $($app.sdkManifestSha256) but this SDK is " +
            "$($sdk.sha). Re-create the application, select the matching SDK, or pass -UpdateSdkPin to " +
            'accept this SDK for the next build.')
    }
    $app.sdkManifestSha256 = $sdk.sha
    $manifestPath = Join-Path $AppRoot 'cjgui-app.json'
    $original = Get-Content -Raw -LiteralPath $manifestPath
    $updated = [regex]::Replace($original, '("sdkManifestSha256"\s*:\s*")[a-f0-9]{64}(")',
        { param($match) $match.Groups[1].Value + $sdk.sha + $match.Groups[2].Value })
    if ($updated -eq $original) { throw "Unable to update the SDK pin in $manifestPath" }
    Set-Content -LiteralPath $manifestPath -Encoding utf8 -Value $updated
    Write-Output "SDK_PIN_UPDATED $manifestPath $($sdk.sha)"
}
if (-not $SdkRoot) {
    $SdkRoot = if ($env:CJGUI_CANGJIE_HOME) { $env:CJGUI_CANGJIE_HOME } else { "D:\cangjie\$($version.cangjie_sdk)\cangjie" }
}
$SdkRoot = [IO.Path]::GetFullPath($SdkRoot).TrimEnd('\')
if (-not (Test-Path -LiteralPath (Join-Path $SdkRoot 'bin/cjc.exe') -PathType Leaf)) {
    throw "Cangjie $($version.cangjie_sdk) is not installed at $SdkRoot. Set -SdkRoot or CJGUI_CANGJIE_HOME."
}
$staged = -not $NoStagedCodegen
if ($staged -and $version.framework_optimization -ne 0) {
    throw "Staged code generation needs a default-optimization framework, this SDK is -O$($version.framework_optimization)."
}

$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($WorkRoot))
if ($drive.AvailableFreeSpace -lt (20GB + $BuildPeak)) {
    throw "Insufficient free space on $($drive.Name): need 20 GiB after an estimated 2 GiB build."
}
[void] [IO.Directory]::CreateDirectory($WorkRoot)
Assert-NoReparse $WorkRoot
$lockPath = Join-Path $WorkRoot '.build.lock'
if (Test-Path -LiteralPath $lockPath) { Assert-NoReparse $lockPath }
$lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
$RunRoot = $null; $scratch = $null; $newInputs = $null; $oldInputs = $null
$retireOldInputs = $false
$Steps = [Collections.Generic.List[object]]::new()
$script:Result = 1
$script:LogBytes = 0
$oldEnvironment = @{ PATH = $env:PATH; TEMP = $env:TEMP; TMP = $env:TMP }
$receiptPath = Join-Path $WorkRoot 'build-receipt.json'
$deliveryPath = Join-Path $WorkRoot 'delivery'
$record = [ordered] @{
    format = 1; application = $app.kind; app = $AppRoot; package = [IO.Path]::GetFileName($AppRoot)
    sdk = $sdkPath; sdk_manifest_sha256 = $sdk.sha; sdk_framework_identity = $sdk.framework_identity
    sdk_version = $version.cangjie_sdk
    sdk_package_version = $version.package_version; staged_codegen = $staged
    steps = $Steps; status = 'starting'; native_only = $NativeOnly.IsPresent
    work_drive_initial_free_bytes = $drive.AvailableFreeSpace
    system_drive_initial_free_bytes = ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:SystemRoot))).AvailableFreeSpace
}
$appRows = Get-AppInputList $AppRoot
$appPin = Get-AppPin $appRows
$record.app_pin = $appPin
$record.app_inputs = @($appRows.Count)
$identity = @{ sdk_manifest_sha256 = $sdk.sha; app_pin = $appPin }

try {
    $owner = Join-Path $WorkRoot 'build-owner.json'
    if (Test-Path -LiteralPath $owner -PathType Leaf) {
        Assert-NoReparse $owner
        $previous = Get-Content -Raw -LiteralPath $owner | ConvertFrom-Json
        if ($previous.format -ne 1 -or $previous.app -ne $AppRoot) {
            throw "Unrecognized build output ownership: $WorkRoot"
        }
    } else {
        if (Get-ChildItem -Force -LiteralPath $WorkRoot | Where-Object { $_.Name -ne '.build.lock' }) {
            throw "Nonempty unowned build directory: $WorkRoot"
        }
        Write-Json $owner @{ format = 1; app = $AppRoot; work = $WorkRoot }
    }
    $remaining = $TargetBudget - (Get-TreeBytes $WorkRoot)
    if ($remaining -lt $BuildPeak) {
        throw "Build outputs would exceed the 10 GiB per-application budget: $WorkRoot (retire old targets or logs)."
    }
    $logs = Join-Path $WorkRoot 'logs'
    [void] [IO.Directory]::CreateDirectory($logs)
    Assert-NoReparse $logs
    $script:LogBytes = Get-TreeBytes $logs
    if ($script:LogBytes -ge $LogBudget) {
        throw "Build log budget reached: $logs. Retain required evidence and retire old owned logs."
    }
    $runId = '{0:yyyyMMddTHHmmssZ}-{1}' -f [DateTime]::UtcNow, [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $RunRoot = Join-Path $logs $runId
    [void] [IO.Directory]::CreateDirectory($RunRoot)
    $scratch = Join-Path $WorkRoot "scratch-$runId"
    [void] [IO.Directory]::CreateDirectory($scratch)

    $mingwHint = ('Pass -Gcc/-Ar, set CJGUI_MINGW_BIN, or put MinGW-w64 ' +
        '(x86_64-w64-mingw32) on PATH.')
    $gccPath = Resolve-MingwTool $Gcc 'gcc.exe' $mingwHint
    $arPath = if ($Ar) {
        Resolve-MingwTool $Ar 'ar.exe' $mingwHint
    } elseif (Test-Path -LiteralPath ($gccPath -replace 'gcc\.exe$', 'ar.exe') -PathType Leaf) {
        $gccPath -replace 'gcc\.exe$', 'ar.exe'
    } else {
        Resolve-MingwTool '' 'ar.exe' $mingwHint
    }
    $record.tools = @(@($gccPath, $arPath) | ForEach-Object { @{ path = $_; sha256 = Get-Sha $_ } })
    foreach ($tool in $record.tools) { Assert-PeX64 $tool.path }
    $env:PATH = "$(Split-Path -Parent $gccPath);$env:PATH"
    $env:TEMP = $scratch; $env:TMP = $scratch
    Invoke-Step 'gcc-target' $gccPath @('-dumpmachine') $WorkRoot
    Invoke-Step 'gcc-version' $gccPath @('--version') $WorkRoot
    Invoke-Step 'ar-version' $arPath @('--version') $WorkRoot
    if ((Get-Content -Raw -LiteralPath (Join-Path $RunRoot 'gcc-target.stdout.log')) -notmatch '^x86_64.*(?:mingw|windows)') {
        throw "C toolchain does not target x86_64 Windows: $gccPath"
    }

    $inputs = Join-Path $WorkRoot 'inputs'
    $reuseInputs = -not $ForceInputs -and (Assert-Inputs $inputs $identity)
    if (-not $reuseInputs) {
        $newInputs = Join-Path $WorkRoot "inputs-$runId"
        [void] [IO.Directory]::CreateDirectory($newInputs)
        Copy-FrameworkInputs $sdkPath $newInputs
        Copy-AppInputs $AppRoot $appRows $newInputs/app
        if ((Test-Path -LiteralPath $inputs) -and
            (Test-Path -LiteralPath (Join-Path $inputs 'inputs.json') -PathType Leaf)) {
            # Owned inputs whose recorded identity no longer matches: keep them
            # aside for recovery until the fresh snapshot is verified and swapped.
            $oldInputs = Join-Path $WorkRoot "previous-$runId"
            Move-Item -LiteralPath $inputs -Destination $oldInputs
            $retireOldInputs = $true
        } elseif (Test-Path -LiteralPath $inputs) {
            throw "Unowned inputs directory: $inputs. Verify it or build with -ForceInputs after moving it aside."
        }
        try {
            Move-Item -LiteralPath $newInputs -Destination $inputs
        } catch {
            if ($oldInputs -and -not (Test-Path -LiteralPath $inputs)) {
                Move-Item -LiteralPath $oldInputs -Destination $inputs
            }
            throw
        }
        $newInputs = $null
        $frameworkRows = @($sdk.manifest.files | Where-Object { $_.path -like 'framework/*' } |
            ForEach-Object { [ordered]@{ path = $_.path.Substring('framework/'.Length); sha256 = $_.sha256 } })
        $nativeRows = @($sdk.manifest.files | Where-Object { $_.path -like 'native/*' } |
            ForEach-Object { [ordered]@{ path = $_.path.Substring('native/'.Length); sha256 = $_.sha256 } })
        Write-InputsRecord $inputs $identity $frameworkRows $nativeRows $appRows
        $record.inputs_refreshed = $true
    } else {
        $record.inputs_refreshed = $false
    }
    $record.inputs = $inputs

    # native bridge: always compiled from the verified inputs (seconds), into the
    # same location the consumer manifest expects.
    $nativeInclude = Join-Path $inputs 'native/include'
    $nativeLib = Join-Path $inputs 'framework/native/lib'
    [void] [IO.Directory]::CreateDirectory($nativeLib)
    # The archive may only contain C units the SDK manifest certified. The
    # staged `native/` tree is checked as a closed set (path, size, hash, no
    # extra file or directory, no reparse point) and the compile list is
    # derived from the manifest rather than from the cache contents.
    $units = @(Assert-NativeInputs $inputs $sdk.manifest)
    $objects = foreach ($unit in $units) {
        $object = Join-Path $scratch "$($unit.BaseName).o"
        Invoke-Step "cc-$($unit.BaseName)" $gccPath @('-std=c11', '-O2', '-D_WIN32_WINNT=0x0A00',
            '-I', $nativeInclude, '-c', $unit.FullName, '-o', $object) $inputs
        $object
    }
    $freshArchive = Join-Path $scratch 'libcjgui_internal_renderer.a'
    Invoke-Step 'archive' $arPath (@('rcs', $freshArchive) + $objects) $inputs
    Invoke-Step 'archive-members' $arPath @('t', $freshArchive) $inputs
    $members = @(Get-Content -LiteralPath (Join-Path $RunRoot 'archive-members.stdout.log'))
    $wanted = @($objects | ForEach-Object { [IO.Path]::GetFileName($_) })
    if (($members -join ',') -ne ($wanted -join ',')) { throw 'Unexpected native archive members.' }
    $archive = Join-Path $nativeLib 'libcjgui_internal_renderer.a'
    [IO.File]::Move($freshArchive, $archive, $true)
    $record.native_archive = @{ path = $archive; sha256 = Get-Sha $archive; members = $members }
    if ($NativeOnly) {
        $record.status = 'native_built'
        # Native-only success must exit 0 and must not leave a failure receipt.
        $script:Result = 0
    } else {
        $cjc = Get-SdkTool $SdkRoot 'bin/cjc.exe'
        $cjpm = Get-SdkTool $SdkRoot 'tools/bin/cjpm.exe'
        $record.tools += @(@($cjc, $cjpm) | ForEach-Object { @{ path = $_; sha256 = Get-Sha $_ } })
        Assert-PeX64 $cjc
        Assert-PeX64 $cjpm
        Invoke-Step 'cjc-version' $cjc @('-v') $WorkRoot
        Invoke-Step 'cjpm-version' $cjpm @('--version') $WorkRoot
        foreach ($label in @('cjc-version', 'cjpm-version')) {
            $text = (Get-Content -Raw -LiteralPath (Join-Path $RunRoot "$label.stdout.log")) +
                (Get-Content -Raw -LiteralPath (Join-Path $RunRoot "$label.stderr.log"))
            if ($text -notmatch ('(?<!\d)' + [regex]::Escape([string]$version.cangjie_sdk) + '(?!\d)')) {
                throw "The selected Cangjie SDK did not report $($version.cangjie_sdk) in $label."
            }
        }
        $toolIdentity = ($record.tools | ForEach-Object { "$($_.path) $($_.sha256)" }) -join "`n"
        $buildKey = "windows-sdk-staged-v1`n$($sdk.sha)`n$appPin`n$staged`n$toolIdentity"
        $target = Join-Path $WorkRoot 'target'
        $targetKey = Join-Path $WorkRoot 'target-input.txt'
        $binary = Join-Path $target 'release/bin/main.exe'
        if (Test-Path -LiteralPath $target) {
            Assert-NoReparse $target
            if (Get-Process -Name main -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $binary }) {
                throw "Close the running build output before reusing its target: $binary"
            }
            if (-not (Test-Path -LiteralPath $targetKey -PathType Leaf)) { throw "Unowned target directory: $target" }
            $oldKey = (Get-Content -Raw -LiteralPath $targetKey).TrimEnd()
            if ($oldKey -ne $buildKey) {
                Remove-Item -Recurse -Force -LiteralPath $target
            }
            $record.reused_cangjie_target = $oldKey -eq $buildKey
        }
        Set-Content -Encoding utf8 -LiteralPath $targetKey -Value $buildKey
        $appDirectory = Join-Path $inputs 'app'
        if ($staged) {
            # The framework prebuilt is a cache of derived inputs, not a new
            # source of truth: it is valid only while the SDK manifest, the
            # selected tools and the staged mode all match, and it is written
            # atomically so a failed build keeps the previous cache.
            $prebuilt = Join-Path $WorkRoot 'prebuilt'
            $prebuiltIdentityPath = Join-Path $prebuilt 'identity.json'
            $reuse = $false
            $prior = $null
            if (Test-Path -LiteralPath $prebuiltIdentityPath -PathType Leaf) {
                $prior = Get-Content -Raw -LiteralPath $prebuiltIdentityPath | ConvertFrom-Json
                $reuse = $prior.framework_identity -eq $sdk.framework_identity -and
                    $prior.sdk_tools -eq $toolIdentity -and
                    $prior.staged -eq $staged -and
                    (Test-Path -LiteralPath (Join-Path $prebuilt 'cjgui/cjgui.cjo') -PathType Leaf) -and
                    (Test-Path -LiteralPath (Join-Path $prebuilt 'cjgui_shared_operation_core/cjgui_shared_operation_core.cjo') -PathType Leaf) -and
                    (Get-Sha (Join-Path $prebuilt 'cjgui/cjgui.cjo')) -eq $prior.metadata_sha256 -and
                    (Get-Sha (Join-Path $prebuilt 'cjgui/libcjgui.a')) -eq $prior.archive_sha256
            }
            if ($reuse) {
                $record.framework_reused = $true
                $record.framework = [ordered] @{ mode = 'windows_staged_codegen_reused'
                    metadata_sha256 = $prior.metadata_sha256; archive_sha256 = $prior.archive_sha256 }
            } else {
                $record.framework_reused = $false
                $freshPrebuilt = Build-FrameworkPrebuilt $cjc $arPath $inputs $scratch $record
                Write-Json (Join-Path $scratch 'prebuilt/identity.json') ([ordered] @{
                    framework_identity = $sdk.framework_identity; sdk_manifest_sha256 = $sdk.sha
                    sdk_tools = $toolIdentity; staged = $staged
                    metadata_sha256 = $record.framework.metadata_sha256
                    archive_sha256 = $record.framework.archive_sha256
                })
                $previousPrebuilt = Join-Path $WorkRoot "prebuilt-previous-$runId"
                if (Test-Path -LiteralPath $prebuilt) {
                    Assert-NoReparse $prebuilt
                    Move-Item -LiteralPath $prebuilt -Destination $previousPrebuilt
                }
                try { Move-Item -LiteralPath (Join-Path $scratch 'prebuilt') -Destination $prebuilt }
                catch {
                    if (-not (Test-Path -LiteralPath $prebuilt) -and (Test-Path -LiteralPath $previousPrebuilt)) {
                        Move-Item -LiteralPath $previousPrebuilt -Destination $prebuilt
                    }
                    throw
                }
                if (Test-Path -LiteralPath $previousPrebuilt) {
                    Remove-Item -Recurse -Force -LiteralPath $previousPrebuilt
                }
            }
            Copy-Item -Recurse -LiteralPath $prebuilt -Destination (Join-Path $scratch 'prebuilt')
            $appDirectory = New-LinkApp $inputs $scratch (Join-Path $scratch 'prebuilt') $record
        } elseif (-not (Test-Path -LiteralPath $targetKey)) {
            Set-Content -Encoding utf8 -LiteralPath $targetKey -Value $buildKey
        }
        if (Test-Path -LiteralPath $binary) { Remove-Item -Force -LiteralPath $binary }
        Invoke-Step 'cjpm-build' $cjpm @('build', '--skip-script', '--target-dir', $target, '-j', "$Jobs", '-V') $appDirectory
        Assert-PeX64 $binary
        $exeHash = Get-Sha $binary
        $record.executable = @{ path = $binary; sha256 = $exeHash; bytes = (Get-Item -LiteralPath $binary).Length }
        # Publish the verified delivery: the previous one stays until the new EXE
        # and its receipt both exist.
        [void] [IO.Directory]::CreateDirectory($deliveryPath)
        $stagedExe = Join-Path $deliveryPath "main-$runId.exe"
        Copy-Item -LiteralPath $binary -Destination $stagedExe
        if ((Get-Sha $stagedExe) -ne $exeHash) { throw 'Published executable changed during copy.' }
        $receipt = $record
        $receipt.published = [ordered] @{ executable = $stagedExe; sha256 = $exeHash }
        $receipt.status = 'built'
        $receipt.exit_code = 0
        Write-Json (Join-Path $RunRoot 'build-result.json') $receipt
        Write-Json $receiptPath $receipt
        foreach ($old in @(Get-ChildItem -File -LiteralPath $deliveryPath -Filter 'main-*.exe' |
                Where-Object { $_.Name -ne [IO.Path]::GetFileName($stagedExe) })) {
            $oldReceipt = $receipt.published
            if ($old.FullName -ne $oldReceipt.executable) { Remove-Item -LiteralPath $old.FullName -Force }
        }
        $script:Result = 0
    }
} catch {
    $record.status = 'failed'
    $record.error = $_.Exception.Message
    [Console]::Error.WriteLine("BUILD FAILED: $($record.error)")
} finally {
    try {
        $obsoleteInputs = if ($retireOldInputs) { $oldInputs } else { $null }
        if ($oldInputs -and -not $retireOldInputs) { $record.retained_recovery_inputs = $oldInputs }
        foreach ($owned in @($scratch, $newInputs, $obsoleteInputs)) {
            if ($owned -and (Test-Path -LiteralPath $owned)) {
                Assert-NoReparse $owned
                if ($KeepScratch -and $owned -eq $scratch) { continue }
                Remove-Item -Recurse -Force -LiteralPath $owned
            }
        }
        $record.work_drive_final_free_bytes = $drive.AvailableFreeSpace
        $record.system_drive_final_free_bytes = ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:SystemRoot))).AvailableFreeSpace
        $record.owned_output_bytes = Get-TreeBytes $WorkRoot
        if (-not $record.Contains('exit_code')) { $record.exit_code = if ($script:Result -eq 0) { 0 } else { 1 } }
        if ($RunRoot) { Write-Json (Join-Path $RunRoot 'build-result.json') $record }
        if ($script:Result -ne 0) {
            $failure = [ordered] @{} + $record
            if ($failure.Contains('published')) { $failure.Remove('published') }
            $failure.status = 'failed'
            $failure.exit_code = 1
            Write-Json (Join-Path $WorkRoot 'last-failure.json') $failure
        }
    } finally {
        $env:PATH = $oldEnvironment.PATH
        $env:TEMP = $oldEnvironment.TEMP
        $env:TMP = $oldEnvironment.TMP
        $lock.Dispose()
    }
}

if ($RunRoot) { Write-Output "BUILD_RESULT $(Join-Path $RunRoot 'build-result.json')" }
if ($script:Result -eq 0 -and -not $NativeOnly) {
    Write-Output "BUILD_RECEIPT $receiptPath"
    Write-Output "APP_EXE $($record.executable.path) $($record.executable.sha256)"
}
exit $script:Result
