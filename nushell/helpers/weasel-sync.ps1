# Link the Windows Weasel Rime user directory to config-sync's Rime config.
# Only moves existing user data to a non-clobbering backup path.
$ErrorActionPreference = 'Stop'

$runningOnWindows = $true
if (Get-Variable IsWindows -ErrorAction SilentlyContinue) {
    $runningOnWindows = [bool]$IsWindows
}
if (-not $runningOnWindows) {
    exit 0
}

$repoRoot = $env:ZSHRC_ROOT
if (-not $repoRoot) {
    $repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}

$syncSource = Join-Path $repoRoot 'config-sync/.config/ibus/rime'
if (-not (Test-Path -LiteralPath $syncSource -PathType Container)) {
    exit 0
}

$rimeDir = $null
try {
    $reg = Get-ItemProperty -Path 'HKCU:\Software\Rime\Weasel' -Name RimeUserDir -ErrorAction Stop
    if ($reg.RimeUserDir) {
        $rimeDir = [string]$reg.RimeUserDir
    }
} catch {
}

if (-not $rimeDir) {
    if ($env:APPDATA) {
        $rimeDir = Join-Path $env:APPDATA 'Rime'
    }
}
if (-not $rimeDir) {
    exit 0
}

$item = Get-Item -LiteralPath $rimeDir -Force -ErrorAction SilentlyContinue
if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    exit 0
}

$backup = "$rimeDir.bak"
$counter = 1
while ($null -ne (Get-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue)) {
    $backup = "$rimeDir.bak.$counter"
    $counter++
}

try {
    if ($item) {
        Write-Host "> Moving existing $rimeDir to $backup..."
        Move-Item -LiteralPath $rimeDir -Destination $backup -Force -ErrorAction Stop
    } else {
        $parent = Split-Path -Parent $rimeDir
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
    }

    Write-Host "> Creating junction $rimeDir -> $syncSource..."
    New-Item -ItemType Junction -Path $rimeDir -Value $syncSource -ErrorAction Stop | Out-Null
} catch {
    Write-Warning "Failed to link Weasel Rime dir: $_"
    Write-Warning "Close Weasel (tray icon -> Exit), then rerun with NURC_SYNC_ENABLED=1 to retry."
    if ($item -and -not (Test-Path -LiteralPath $rimeDir) -and (Test-Path -LiteralPath $backup)) {
        try {
            Move-Item -LiteralPath $backup -Destination $rimeDir -ErrorAction Stop
        } catch {
        }
    }
    exit 0
}

Write-Host '[nurc] Done! Restart Weasel to reload the config.'
exit 0
