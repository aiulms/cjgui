#requires -Version 7.0
<#
.SYNOPSIS
  Create an ordinary CJGUI Windows application from the bundled starter template.

.DESCRIPTION
  The new project is written next to the SDK or anywhere else; it records the
  SDK it was created from as a relative path plus the SDK manifest hash, so the
  pair can be moved together and a different SDK cannot be substituted
  silently. The SDK itself is never modified.

  Starters (-Template) and what the created project contains:
    ui-only            plain hand-written interface; no public operation
                       listener, no runtime generated region, no example
                       business library.
    mixed-form         handwritten area plus a runtime generated region and
                       the same-version TCP/ACL public client over one
                       business owner.
    document-workbench single-window document workbench over the same-version
                       CjguiTextDocumentWorkspace (open/edit/save/undo,
                       read-only view, typed document client).
    workspace-workbench two real windows over one shared document owner with a
                       runtime generated region per window; ships its resources
                       folder (beacon image), a workspace.cfg and two sample
                       documents, so the created project builds and runs as is.
    asset-library      the rule-set consumer (images, tree, table, views).
    prototype-host     the prototype host (single window and declared
                       multi-window v2 workspaces) with two sample projects.

  The new project is complete as the template ships it: create_app only copies
  the template and substitutes the package placeholders.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateSet('ui-only', 'mixed-form', 'document-workbench', 'workspace-workbench', 'asset-library', 'prototype-host')] [string] $Template,
    [Parameter(Mandatory)] [string] $Destination,
    [string] $Name,
    [string] $SdkRoot,
    [switch] $NoRuleEntry
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version Latest

function Get-Sha([string] $Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

if (-not $SdkRoot) { $SdkRoot = Split-Path -Parent $PSScriptRoot }
$SdkRoot = [IO.Path]::GetFullPath($SdkRoot).TrimEnd('\')
$manifestPath = Join-Path $SdkRoot 'source-manifest.json'
$versionPath = Join-Path $SdkRoot 'VERSION.json'
foreach ($required in @($manifestPath, $versionPath, (Join-Path $SdkRoot 'templates'))) {
    if (-not (Test-Path -LiteralPath $required)) {
        throw "Not a CJGUI development-preview SDK (missing $required). Pass -SdkRoot explicitly."
    }
}
$manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
$version = Get-Content -Raw -LiteralPath $versionPath | ConvertFrom-Json
if ($manifest.format -ne 1 -or $manifest.profile -ne 'windows-x64-dev-preview') {
    throw "Unsupported SDK manifest profile: $manifestPath"
}
$sdkSha = Get-Sha $manifestPath

# Template folder names drop the platform prefix; the SDK ships both starters
# under `templates/` (ui_only, mixed_form).
$templateRoot = Join-Path $SdkRoot ('templates/' + $Template.Replace('-', '_'))
if (-not (Test-Path -LiteralPath $templateRoot -PathType Container)) {
    throw "SDK template is missing: $templateRoot"
}

$Destination = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
if (Test-Path -LiteralPath $Destination) {
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        throw "Destination exists and is not a directory: $Destination"
    }
    if (@(Get-ChildItem -Force -LiteralPath $Destination).Count -gt 0) {
        throw "Destination is not empty; choose a new directory (existing files are never overwritten): $Destination"
    }
}
if (-not $Name) {
    $Name = [IO.Path]::GetFileName($Destination)
    $Name = ($Name.ToLowerInvariant() -replace '[^a-z0-9_]', '_') -replace '^[^a-z]+', ''
    if (-not $Name) { $Name = 'cjgui_app' }
}
if ($Name -notmatch '^[a-z][a-z0-9_]*$') { throw "Package name must be lowercase [a-z][a-z0-9_]*: $Name" }

$sdkRelative = [IO.Path]::GetRelativePath($Destination, $SdkRoot).Replace('\', '/')
if ($sdkRelative -match '\s') {
    Write-Warning "The relative SDK path contains whitespace ($sdkRelative); builds still work, but keep it stable."
}

[void] [IO.Directory]::CreateDirectory($Destination)
$substitutions = [ordered] @{
    '__CJGUI_APP_NAME__' = $Name
    '__CJGUI_SDK_RELATIVE__' = $sdkRelative
    '__CJGUI_SDK_VERSION__' = [string]$version.cangjie_sdk
    '__CJGUI_SDK_MANIFEST_SHA256__' = $sdkSha
    '__CJGUI_PACKAGE_VERSION__' = [string]$version.package_version
}
$written = 0
foreach ($entry in Get-ChildItem -Force -Recurse -LiteralPath $templateRoot) {
    if ($entry.PSIsContainer) { continue }
    $relative = [IO.Path]::GetRelativePath($templateRoot, $entry.FullName)
    if ($relative -match '\.template$') { $relative = $relative -replace '\.template$', '' }
    $targetPath = Join-Path $Destination $relative
    [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $targetPath))
    $isText = $entry.Extension -in @('.cj', '.toml', '.json', '.py', '.md', '.txt', '.template')
    if ($isText) {
        $text = Get-Content -Raw -LiteralPath $entry.FullName
        foreach ($key in $substitutions.Keys) { $text = $text.Replace($key, $substitutions[$key]) }
        Set-Content -LiteralPath $targetPath -Encoding utf8 -Value $text -NoNewline
    } else {
        Copy-Item -LiteralPath $entry.FullName -Destination $targetPath
    }
    $written++
}
if (-not (Test-Path -LiteralPath (Join-Path $Destination 'cjpm.toml'))) { throw 'The template did not produce cjpm.toml' }
if (-not (Test-Path -LiteralPath (Join-Path $Destination 'cjgui-app.json'))) { throw 'The template did not produce cjgui-app.json' }

# A declared working directory must be part of the starter: the application
# resolves its relative resources there at launch. An incomplete SDK template is
# reported, never patched with an empty directory or a placeholder file.
$appManifest = Get-Content -Raw -LiteralPath (Join-Path $Destination 'cjgui-app.json') | ConvertFrom-Json
if ($appManifest.PSObject.Properties['workingDirectory'] -and $appManifest.workingDirectory -and
    $appManifest.workingDirectory -ne 'app') {
    $resourcesRoot = Join-Path $Destination ([string] $appManifest.workingDirectory)
    if (-not (Test-Path -LiteralPath $resourcesRoot -PathType Container)) {
        throw ("The template declares workingDirectory='{0}' but ships no such folder; the SDK starter is incomplete: {1}" -f
            $appManifest.workingDirectory, $templateRoot)
    }
}

# Project rule entry: a relative pointer to the bundled skill snapshot. An
# existing AGENTS.md is preserved and appended to, never replaced.
if (-not $NoRuleEntry) {
    $rulePath = Join-Path $Destination 'AGENTS.md'
    $skillRelative = [IO.Path]::GetRelativePath($Destination,
        (Join-Path $SdkRoot 'skill/cjgui-app-dev/SKILL.md')).Replace('\', '/')
    $buildRelative = [IO.Path]::GetRelativePath($Destination,
        (Join-Path $SdkRoot 'tools/build_app.ps1')).Replace('\', '/')
    $runRelative = [IO.Path]::GetRelativePath($Destination,
        (Join-Path $SdkRoot 'tools/run_app.ps1')).Replace('\', '/')
    $lines = @(
        '# 本项目是 CJGUI Windows 应用',
        '',
        ('创建来源：CJGUI 开发预览包 {0}（Cangjie {1}，SDK 清单 {2}）。' -f $version.package_version,
            $version.cangjie_sdk, $sdkSha),
        '',
        ('- 应用开发规则与 API 检索入口（随包技能，相对本工程解析）：`{0}`' -f $skillRelative),
        ('- 构建：`pwsh -NoProfile -File "{0}" -AppRoot .`' -f $buildRelative),
        ('- 运行：`pwsh -NoProfile -File "{0}" -AppRoot . -RunName first-run`' -f $runRelative),
        '- 业务字段与校验规则在 `src/` 内维护，不需要修改 SDK、平台桥或生成器。'
    )
    $rule = ($lines -join "`n")
    if (Test-Path -LiteralPath $rulePath -PathType Leaf) {
        Add-Content -LiteralPath $rulePath -Encoding utf8 -Value "`n$rule"
    } else {
        Set-Content -LiteralPath $rulePath -Encoding utf8 -Value $rule
    }
}

Write-Output "CREATED $Destination"
Write-Output "PACKAGE $Name"
Write-Output "SDK $SdkRoot"
Write-Output "SDK_MANIFEST_SHA256 $sdkSha"
Write-Output "FILES $written"
Write-Output ("NEXT_BUILD pwsh -NoProfile -File `"{0}`" -AppRoot `"{1}`"" -f (Join-Path $SdkRoot 'tools/build_app.ps1'), $Destination)
Write-Output ("NEXT_RUN pwsh -NoProfile -File `"{0}`" -AppRoot `"{1}`" -RunName first-run" -f (Join-Path $SdkRoot 'tools/run_app.ps1'), $Destination)
