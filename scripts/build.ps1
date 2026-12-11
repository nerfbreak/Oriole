$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repoRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $repoRoot 'dist'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# Each module: source directory (relative to repo root), the files unique to it,
# and whether it ships the uninstall hook. Everything else is common to all three.
$modules = @(
    @{
        Id        = 'oriole_tuner'
        Src       = ''
        Extra     = @('common/tunables.sh', 'common/lib.sh', 'common/backup.sh', 'common/watchdog.sh')
        Uninstall = $true
    },
    @{
        Id        = 'petit_planet_opt'
        Src       = 'petit_planet_opt'
        Extra     = @('common/presets.sh', 'common/lib.sh')
        Uninstall = $true
    },
    @{
        Id        = 'hok_opt'
        Src       = 'hok_opt'
        Extra     = @('common/presets.sh', 'common/lib.sh', 'common/watchdog.sh')
        Uninstall = $true
    }
)

New-Item -ItemType Directory -Force -Path $distDir | Out-Null

function Get-ModuleVersion {
    param([string]$ModuleProp)
    $line = Select-String -Path $ModuleProp -Pattern '^version=' | Select-Object -First 1
    if (-not $line) { throw "No version= line in $ModuleProp" }
    return ($line.Line -replace '^version=', '').Trim()
}

# Shared files live once in the repo-root common/ directory. A module that
# ships one of them gets the root copy, so no module keeps a drifting duplicate.
function Resolve-SourcePath {
    param([string]$ModuleRoot, [string]$Rel)
    $local = Join-Path $ModuleRoot ($Rel -replace '/', '\')
    if (Test-Path -LiteralPath $local) { return $local }
    $shared = Join-Path (Join-Path $repoRoot 'common') (Split-Path -Leaf $Rel)
    if (Test-Path -LiteralPath $shared) { return $shared }
    return $local
}

$built = @()

foreach ($mod in $modules) {
    $moduleRoot = if ($mod.Src) { Join-Path $repoRoot $mod.Src } else { $repoRoot }
    $version = Get-ModuleVersion (Join-Path $moduleRoot 'module.prop')
    $zipName = "$($mod.Id)-$version.zip"
    $zipPath = Join-Path $distDir $zipName

    $entries = @('module.prop', 'module.yaml', 'customize.sh', 'service.sh', 'action.sh') + $mod.Extra + @('webroot/index.html')
    if ($mod.Uninstall) { $entries += 'uninstall.sh' }

    if (Test-Path $zipPath) { Remove-Item -Force $zipPath }

    $stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("$($mod.Id)_stage_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

    try {
        $zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($rel in $entries) {
                $src = Resolve-SourcePath -ModuleRoot $moduleRoot -Rel $rel
                if (-not (Test-Path -LiteralPath $src)) {
                    throw "Missing required module file: $src"
                }

                $staged = Join-Path $stageDir ($rel -replace '/', '\')
                $stagedParent = Split-Path -Parent $staged
                New-Item -ItemType Directory -Force -Path $stagedParent | Out-Null

                if ($rel -match '\.(sh|html|yaml)$' -or $rel -eq 'module.prop') {
                    $content = [System.IO.File]::ReadAllText($src, $utf8NoBom) -replace "`r`n", "`n"
                    [System.IO.File]::WriteAllText($staged, $content, $utf8NoBom)
                } else {
                    Copy-Item -LiteralPath $src -Destination $staged -Force
                }

                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $zip,
                    $staged,
                    $rel,
                    [System.IO.Compression.CompressionLevel]::Optimal
                ) | Out-Null
            }
        }
        finally {
            $zip.Dispose()
        }

        $verifyZip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            Write-Host "Built $zipPath ($($verifyZip.Entries.Count) entries):"
            foreach ($entry in $verifyZip.Entries) {
                if ($entry.FullName -match '\\') {
                    throw "Invalid backslash in zip entry: $($entry.FullName)"
                }
                Write-Host ("  {0} ({1} bytes)" -f $entry.FullName, $entry.Length)
            }
        }
        finally {
            $verifyZip.Dispose()
        }

        $built += $zipPath
    }
    finally {
        if (Test-Path -LiteralPath $stageDir) {
            Remove-Item -Recurse -Force -LiteralPath $stageDir
        }
    }
}

Write-Host ""
Write-Host "Built $($built.Count) modules into $distDir"
