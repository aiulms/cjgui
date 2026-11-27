#!/usr/bin/env python3
"""Sync an exact export through the existing winbox channel; replace only intact owned inputs."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    source = args.source.resolve()
    manifest = source / "source-manifest.json"
    lock = json.loads(manifest.read_bytes())
    pin = hashlib.sha256(manifest.read_bytes()).hexdigest()
    expected = {"source-manifest.json", *(r["path"] for r in lock["files"])}
    if lock["application"] != "cjgui_windows_mixed_form_app":
        raise ValueError("unexpected source application")
    if {p.relative_to(source).as_posix() for p in source.rglob("*") if p.is_file()} != expected:
        raise ValueError("unexpected source files")
    for row in lock["files"]:
        path = source / row["path"]
        if not path.resolve().is_relative_to(source) or path.is_symlink():
            raise ValueError("source link or escape")
        if hashlib.sha256(path.read_bytes()).hexdigest() != row["sha256"]:
            raise ValueError(f"changed input: {path}")
    token = pin[:12] + '-' + uuid.uuid4().hex[:12]
    remote = f"D:/cjgui/work/physical-20261111/source-{token}.tar"
    script = r'''
$ErrorActionPreference='Stop'
$dest='D:\cjgui\src\mixed-form'
$fresh=$dest+'-incoming-PIN'
$old=$dest+'-previous-PIN'
$archive='REMOTE'
function Verify([string]$root) {
    if((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'destination is a reparse point'}
    $m=Get-Content -Raw -LiteralPath ($root+'\source-manifest.json') | ConvertFrom-Json
    if($m.application -ne 'cjgui_windows_mixed_form_app'){throw 'unowned destination'}
    $known=@('source-manifest.json')+@($m.files.path)
    foreach($f in Get-ChildItem -Recurse -Force -LiteralPath $root){
        if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'destination contains a reparse point'}
        if($f.PSIsContainer){continue}
        $rel=[IO.Path]::GetRelativePath($root,$f.FullName).Replace('\','/')
        if($rel -notin $known -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'unindexed destination file'}
    }
    foreach($r in $m.files){
        if($r.path -notmatch '^[A-Za-z0-9_./-]+$' -or $r.path -match '(^|/)\.{1,2}(/|$)'){throw 'invalid manifest path'}
        $p=Join-Path $root $r.path
        if((Get-FileHash -LiteralPath $p).Hash.ToLowerInvariant() -ne $r.sha256){throw "changed destination input: $p"}
    }
}
$lock=$null
$createdFresh=$false
try {
    $lock=[IO.File]::Open('D:\cjgui\work\physical-20261111\source-sync.lock','OpenOrCreate','ReadWrite','None')
    if(Test-Path $dest){Verify $dest}
    if((Test-Path $fresh) -or (Test-Path $old)){throw 'interrupted prior sync requires inspection'}
    if(([IO.DriveInfo]::new('D:\')).AvailableFreeSpace -lt 22GB){throw 'insufficient disk space'}
    [void][IO.Directory]::CreateDirectory($fresh)
    $createdFresh=$true
    & tar.exe -xf $archive -C $fresh
    if($LASTEXITCODE -ne 0){throw 'source extraction failed'}
    Verify $fresh
    if((Get-FileHash ($fresh+'\source-manifest.json')).Hash.ToLowerInvariant() -ne 'FULLPIN'){throw 'wrong source pin'}
    if(Test-Path $dest){Move-Item -LiteralPath $dest -Destination $old}
    try {Move-Item -LiteralPath $fresh -Destination $dest}
    catch {if(Test-Path $old){Move-Item -LiteralPath $old -Destination $dest};throw}
    if(Test-Path $old){Remove-Item -LiteralPath $old -Recurse -Force}
    Write-Output 'SYNCED FULLPIN'
} finally {
    try {
        if($createdFresh -and (Test-Path $fresh)){Remove-Item -LiteralPath $fresh -Recurse -Force}
        if(Test-Path $archive){Remove-Item -LiteralPath $archive -Force}
    } finally {if($null -ne $lock){$lock.Dispose()}}
}
'''.replace("FULLPIN", pin).replace("PIN", token).replace("REMOTE", remote)
    with tempfile.TemporaryDirectory(prefix=".win-sync-", dir=source.parent) as work:
        archive = Path(work) / "source.tar"
        with tarfile.open(archive, "w") as tar:
            for name in sorted(expected):
                tar.add(source / name, arcname=name, recursive=False)
        pushed = subprocess.run(["winbox", "push", str(archive), remote])
        if pushed.returncode:
            script = f"if(Test-Path -LiteralPath '{remote}'){{Remove-Item -LiteralPath '{remote}' -Force}}"
        encoded = base64.b64encode(script.encode("utf-16le")).decode()
        result = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "winbox",
                                 "pwsh.exe -NoProfile -EncodedCommand " + encoded])
        if result.returncode:
            raise RuntimeError(f"sync failed; inspect owned transfer/rollback paths for {token}")
        if pushed.returncode:
            raise RuntimeError("source upload failed; removed this transfer's partial archive")
    print(json.dumps({"destination": "D:\\cjgui\\src\\mixed-form", "manifest_sha256": pin}))


if __name__ == "__main__":
    main()
