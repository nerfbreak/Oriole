$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'petit_planet_opt'
$distDir = Join-Path $repoRoot 'dist'
$zipPath = Join-Path $distDir 'petit_planet_opt-v1.0.0.zip'

$entries = @(
    'module.prop',
    'customize.sh',
    'service.sh',
    'action.sh',
    'common/presets.sh',
    'webroot/index.html'
)

New-Item -ItemType Directory -Force -Path $distDir | Out-Null
if (Test-Path $zipPath) {
    Remove-Item -Force $zipPath
}

$stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("petit_planet_opt_stage_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

try {
    $zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($rel in $entries) {
            $src = Join-Path $moduleRoot ($rel -replace '/', '\')
            if (-not (Test-Path -LiteralPath $src)) {
                throw "Missing required module file: $src"
            }

            $staged = Join-Path $stageDir ($rel -replace '/', '\')
            $stagedParent = Split-Path -Parent $staged
            New-Item -ItemType Directory -Force -Path $stagedParent | Out-Null

            if ($rel -match '\.(sh|html)$' -or $rel -eq 'module.prop') {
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
}
finally {
    if (Test-Path -LiteralPath $stageDir) {
        Remove-Item -Recurse -Force -LiteralPath $stageDir
    }
}
