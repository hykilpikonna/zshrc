# Shared zshrc auto-update helpers sourced by powershell.ps1 and Nushell's
# isolated PowerShell updater wrapper.

function Get-ExternalCommandPath {
    param([Parameter(Mandatory = $true)][string]$Command)
    $cmd = Get-Command $Command -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Start-ZshrcAutoUpdate {
    if (-not (Get-ExternalCommandPath git)) { return }
    if ($env:PWSHRC_UPDATE_DISABLED -or $env:ZSHRC_UPDATE_DISABLED) { return }
    if (-not (Test-Path -LiteralPath (Join-Path $env:ZSHRC_ROOT '.git') -PathType Container)) { return }

    $root = $env:ZSHRC_ROOT
    $remoteRef = if ($env:ZSHRC_UPDATE_REF) { $env:ZSHRC_UPDATE_REF } else { 'origin/master' }
    $verboseUpdate = [bool]$env:ZSHRC_UPDATE_VERBOSE

    Start-Job -Name "zshrc-auto-update-$PID" -ArgumentList $root, $remoteRef, $verboseUpdate -ScriptBlock {
        param([string]$Root, [string]$RemoteRef, [bool]$VerboseUpdate)

        $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $git) { return }
        $git = $git.Source

        $oldLocation = Get-Location
        Set-Location -LiteralPath $Root
        $lockDir = Join-Path $Root '.git/zshrc-update.lock'
        $lockStaleSeconds = 1800
        $defaultSubmodules = @(
            'plugins/zsh-autosuggestions',
            'plugins/nanorc',
            'plugins/find-the-command'
        )
        $rimeSubmodules = @(
            'config-sync/.config/ibus/rime/_submodules/rime-ice',
            'config-sync/.config/ibus/rime/_submodules/rime-kagiroi'
        )

        function Test-UpdateLockStale {
            if (-not (Test-Path -LiteralPath $lockDir -PathType Container)) { return $false }

            try {
                $lockItem = Get-Item -LiteralPath $lockDir -ErrorAction Stop
                return (([DateTime]::UtcNow - $lockItem.LastWriteTimeUtc).TotalSeconds -gt $lockStaleSeconds)
            } catch {
                return $false
            }
        }

        function New-UpdateLock {
            try {
                New-Item -ItemType Directory -Path $lockDir -ErrorAction Stop | Out-Null
            } catch {
                if (-not (Test-UpdateLockStale)) { return $false }

                Remove-Item -LiteralPath $lockDir -Recurse -Force -ErrorAction SilentlyContinue
                try {
                    New-Item -ItemType Directory -Path $lockDir -ErrorAction Stop | Out-Null
                } catch {
                    return $false
                }
            }

            $ownerFile = Join-Path $lockDir 'owner'
            Set-Content -LiteralPath $ownerFile -Value "$PID" -Encoding ASCII -Force -ErrorAction SilentlyContinue
            return $true
        }

        if (-not (New-UpdateLock)) {
            Set-Location -LiteralPath ($oldLocation.Path)
            return
        }

        $stashCreated = $false
        function Invoke-UpdateGit { & $git @args }
        function Test-UpdateFlagEnabled {
            param([AllowEmptyString()][string]$Value)
            return $Value -match '^(1|true|yes|on)$'
        }
        function Test-UpdateRimeSubmodules {
            if ($env:ZSHRC_UPDATE_RIME_SUBMODULES) {
                return (Test-UpdateFlagEnabled $env:ZSHRC_UPDATE_RIME_SUBMODULES)
            }
            if ($env:ZSHRC_INSTALL_RIME_SUBMODULES) {
                return (Test-UpdateFlagEnabled $env:ZSHRC_INSTALL_RIME_SUBMODULES)
            }

            foreach ($path in $rimeSubmodules) {
                $submoduleGit = Join-Path (Join-Path $Root $path) '.git'
                if (Test-Path -LiteralPath $submoduleGit) { return $true }
            }

            return $false
        }
        function Update-RepoSubmodules {
            $defaultSubmoduleArgs = @('submodule', 'update', '--init', '--recursive', '--depth', '1', '--') + $defaultSubmodules
            Invoke-UpdateGit @defaultSubmoduleArgs *> $null
            if ($LASTEXITCODE -ne 0) { return $false }

            if (Test-UpdateRimeSubmodules) {
                $rimeSubmoduleArgs = @('submodule', 'update', '--init', '--recursive', '--depth', '1', '--') + $rimeSubmodules
                Invoke-UpdateGit @rimeSubmoduleArgs *> $null
                if ($LASTEXITCODE -ne 0) { return $false }
            }

            return $true
        }
        function Test-UpdateDirty {
            Invoke-UpdateGit diff --quiet --ignore-submodules -- *> $null
            if ($LASTEXITCODE -ne 0) { return $true }
            Invoke-UpdateGit diff --cached --quiet --ignore-submodules -- *> $null
            if ($LASTEXITCODE -ne 0) { return $true }
            $others = Invoke-UpdateGit ls-files --others --exclude-standard
            return [bool]$others
        }
        function Save-UpdateStash {
            if (Test-UpdateDirty) {
                Invoke-UpdateGit stash push -u -m "zshrc auto-update before applying $RemoteRef" *> $null
                if ($LASTEXITCODE -eq 0) { $script:stashCreated = $true }
            }
        }
        function Restore-UpdateStash {
            if (-not $script:stashCreated) { return $true }
            Invoke-UpdateGit stash pop *> $null
            return ($LASTEXITCODE -eq 0)
        }
        function Write-UpdateNotification {
            param([Parameter(Mandatory = $true)][string]$Message)

            $notificationFile = Join-Path $Root '.git/zshrc-update-notification'
            Set-Content -LiteralPath $notificationFile -Value $Message -Encoding UTF8 -Force -ErrorAction SilentlyContinue
        }
        function Optimize-UpdateGitHistory {
            if ($env:ZSHRC_UPDATE_KEEP_HISTORY) { return }

            Invoke-UpdateGit fetch --quiet --depth 1 --prune origin *> $null
            Invoke-UpdateGit reflog expire --expire=now --expire-unreachable=now --all *> $null
            Invoke-UpdateGit gc --prune=now *> $null

            $submodules = Invoke-UpdateGit submodule status --recursive 2>$null
            foreach ($line in @($submodules)) {
                $trimmed = "$line".Trim()
                if (-not $trimmed) { continue }

                $parts = $trimmed -split '\s+'
                if ($parts.Count -lt 2) { continue }

                $path = $parts[1]
                & $git -C $path fetch --quiet --depth 1 --prune origin *> $null
                & $git -C $path reflog expire --expire=now --expire-unreachable=now --all *> $null
                & $git -C $path gc --prune=now *> $null
            }
        }

        try {
            Invoke-UpdateGit fetch origin --quiet *> $null
            $fetched = $LASTEXITCODE -eq 0
            Invoke-UpdateGit rev-parse --verify --quiet $RemoteRef *> $null
            if ($fetched -and $LASTEXITCODE -eq 0) {
                $updateOk = $true
                Invoke-UpdateGit merge-base --is-ancestor HEAD $RemoteRef *> $null
                if ($LASTEXITCODE -ne 0) {
                    Save-UpdateStash
                    Invoke-UpdateGit reset --hard $RemoteRef *> $null
                    if ($LASTEXITCODE -eq 0) {
                        if (Update-RepoSubmodules) {
                            if (Restore-UpdateStash) {
                                Write-UpdateNotification 'Updated after history rewrite. Open a new shell to load the latest rc.'
                            } else {
                                $updateOk = $false
                                Write-UpdateNotification 'Updated, but saved local changes need manual conflict resolution.'
                            }
                        } else {
                            $updateOk = $false
                        }
                    } else {
                        $updateOk = $false
                    }
                } else {
                    $updates = Invoke-UpdateGit log "HEAD..$RemoteRef" --oneline
                    if ($updates) {
                        Save-UpdateStash
                        Invoke-UpdateGit merge --ff-only $RemoteRef *> $null
                        if ($LASTEXITCODE -eq 0) {
                            if (Update-RepoSubmodules) {
                                if (Restore-UpdateStash) {
                                    Write-UpdateNotification 'Updated. Open a new shell to load the latest rc.'
                                } else {
                                    $updateOk = $false
                                    Write-UpdateNotification 'Updated, but saved local changes need manual conflict resolution.'
                                }
                            } else {
                                $updateOk = $false
                            }
                        } else {
                            $updateOk = $false
                        }
                    }
                }

                if ($updateOk) { Optimize-UpdateGitHistory }
            } elseif ($VerboseUpdate) {
                Write-Output 'Update check failed.'
            }
        } finally {
            Remove-Item -LiteralPath $lockDir -Recurse -Force -ErrorAction SilentlyContinue
            Set-Location -LiteralPath ($oldLocation.Path)
        }
    } | Out-Null
}
