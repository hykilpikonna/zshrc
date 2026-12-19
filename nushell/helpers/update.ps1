# Run the shared PowerShell updater in an isolated process.
param(
    [string]$RepoRoot
)

$ErrorActionPreference = 'Continue'

if (-not $RepoRoot) {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}
$env:ZSHRC_ROOT = $RepoRoot
$env:SCR = Join-Path $RepoRoot 'scripts'

$helper = Join-Path (Join-Path $RepoRoot 'scripts') 'helpers/update.ps1'
if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) {
    exit 0
}

try {
    . $helper
} catch {
    exit 0
}

if (-not (Get-Command Start-ZshrcAutoUpdate -CommandType Function -ErrorAction SilentlyContinue)) {
    exit 0
}

try {
    Start-ZshrcAutoUpdate
} catch {
    exit 0
}

Get-Job -ErrorAction SilentlyContinue |
    Wait-Job -ErrorAction SilentlyContinue |
    Out-Null
Get-Job -ErrorAction SilentlyContinue |
    Remove-Job -Force -ErrorAction SilentlyContinue

exit 0
