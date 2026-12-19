# Async repository updater and user extra rc for Nushell.
# On Unix the existing zsh updater is reused; on Windows the existing
# PowerShell updater function is extracted from powershell.ps1 without
# sourcing the full profile. NURC_UPDATE_DISABLED=1 / ZSHRC_UPDATE_DISABLED=1
# suppress updates.

do {
    let flag_disabled = {|value|
        let normalized = (($value | default "") | into string | str trim | str lowercase)
        ($normalized != "") and (not ($normalized in ["0" "false" "no" "off"]))
    }

    let disabled = (
        (do $flag_disabled ($env.NURC_UPDATE_DISABLED? | default ""))
        or (do $flag_disabled ($env.ZSHRC_UPDATE_DISABLED? | default ""))
    )
    let platform_disabled = if ($nu.os-info.name == "windows") {
        do $flag_disabled ($env.PWSHRC_UPDATE_DISABLED? | default "")
    } else {
        false
    }

    if $nu.is-interactive and (not $disabled) and (not $platform_disabled) {
        let nurc_dir = ($env.NURC_DIR? | default ($env.ZSHRC_ROOT | path join "nushell"))
        let scr = ($env.SCR? | default ($env.ZSHRC_ROOT | path join "scripts"))

        if ($nu.os-info.name == "windows") {
            let helper = ($nurc_dir | path join "helpers" "update.ps1")
            let powershell = if (has powershell) {
                "powershell"
            } else if (has pwsh) {
                "pwsh"
            } else {
                null
            }

            if ($powershell != null) and ($helper | path exists) {
                let launcher = '$ErrorActionPreference = "Stop"; $helper = $env:NURC_UPDATE_HELPER; if (-not $helper) { exit 0 }; $exe = (Get-Process -Id $PID).Path; $q = [string][char]34; $quoted = $q + $helper + $q; Start-Process -FilePath $exe -ArgumentList @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", $quoted) -WindowStyle Hidden'

                try {
                    with-env {
                        NURC_UPDATE_HELPER: $helper
                    } {
                        ^$powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $launcher | ignore
                    }
                } catch {
                    # Updates are best-effort and must not interrupt startup.
                }
            }
        } else if (has zsh) {
            let update_script = ($scr | path join "includes" "init" "update.sh")
            let detach_script = ($nurc_dir | path join "helpers" "detach.sh")

            if ($update_script | path exists) and ($detach_script | path exists) {
                let update_path = (($env.PATH? | default []) | prepend ($scr | path join "bin"))

                try {
                    with-env {
                        SCR: $scr
                        ZSHRC_UPDATE_ASYNC_CHILD: "1"
                        PATH: $update_path
                    } {
                        ^sh $detach_script "zsh" "-f" $update_script
                    }
                } catch {
                    # Updates are best-effort and must not interrupt startup.
                }
            }
        }
    }
}

source (if (($nu.home-dir | path join "extra.rc.nu") | path exists) {
    ($nu.home-dir | path join "extra.rc.nu")
} else {
    null
})
