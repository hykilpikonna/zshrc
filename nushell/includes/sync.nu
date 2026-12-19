# Opt-in config sync for Nushell.
# Mirrors fish/includes/config-sync.fish on Unix and powershell.ps1's Weasel
# Rime junction on Windows. Enable with NURC_SYNC_ENABLED=1; suppress with
# NURC_SYNC_DISABLED=1.

$env.CFGSYNC = ($env.ZSHRC_ROOT | path join "config-sync")

do {
    let flag_enabled = {|value|
        let normalized = (($value | default "") | into string | str trim | str lowercase)
        $normalized in ["1" "true" "yes" "on"]
    }
    let flag_disabled = {|value|
        let normalized = (($value | default "") | into string | str trim | str lowercase)
        ($normalized != "") and (not ($normalized in ["0" "false" "no" "off"]))
    }

    let sync_enabled = (do $flag_enabled ($env.NURC_SYNC_ENABLED? | default ""))
    let sync_disabled = (do $flag_disabled ($env.NURC_SYNC_DISABLED? | default ""))

    if $nu.is-interactive and $sync_enabled and (not $sync_disabled) {
        let home = $nu.home-dir
        let config_root = $env.CFGSYNC

        if ($nu.os-info.name == "windows") {
            let nurc_dir = ($env.NURC_DIR? | default ($env.ZSHRC_ROOT | path join "nushell"))
            let helper = ($nurc_dir | path join "helpers" "weasel-sync.ps1")
            let powershell = if (has powershell) {
                "powershell"
            } else if (has pwsh) {
                "pwsh"
            } else {
                null
            }

            if ($powershell != null) and ($helper | path exists) {
                try {
                    ^$powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $helper
                } catch { |err|
                    print -e $"[nurc] Weasel config sync failed: ($err.msg)"
                }
            }
        } else {
            let mappings = [
                { target: ".ssh/config", source: "ssh-config" }
                { target: ".ssh/rc", source: "ssh-rc" }
                { target: ".nanorc", source: "nanorc" }
                { target: ".condarc", source: ".condarc" }
                {
                    target: ".java/.userPrefs/com/cburch/logisim/prefs.xml"
                    source: ".java/.userPrefs/com/cburch/logisim/prefs.xml"
                }
                { target: ".config/micro", source: ".config/micro" }
                { target: ".config/mako", source: ".config/mako" }
                { target: ".config/kitty", source: ".config/kitty" }
                { target: ".config/tmux", source: ".config/tmux" }
                {
                    target: ".ipython/profile_default/startup/ipython_init.py"
                    source: "ipython_init.py"
                }
                { target: ".local/share/fcitx5/rime", source: ".config/ibus/rime" }
                { target: ".local/share/fcitx5/themes", source: ".config/fcitx5/themes" }
            ]

            let choose_backup = {|target|
                mut candidate = $"($target).bak"
                mut counter = 1
                while (($candidate | path type | default "") != "") {
                    $candidate = $"($target).bak.($counter)"
                    $counter = $counter + 1
                }
                $candidate
            }

            for mapping in $mappings {
                let source = ($config_root | path join $mapping.source)
                let target = ($home | path join $mapping.target)

                if ($source | path exists) {
                    let target_type = ($target | path type | default "")

                    if $target_type != "symlink" {
                        let parent = ($target | path dirname)
                        let made_parent = (try { mkdir $parent; true } catch { false })

                        if $made_parent {
                            let moved = if $target_type != "" {
                                let backup = (do $choose_backup $target)
                                try {
                                    mv $target $backup
                                    print $"[nurc] Moved existing ($target) to ($backup)"
                                    { moved: true, backup: $backup }
                                } catch { |err|
                                    print -e $"[nurc] Could not back up ($target): ($err.msg)"
                                    { moved: false, backup: "" }
                                }
                            } else {
                                { moved: false, backup: "" }
                            }

                            if ($moved.moved or $target_type == "") {
                                let link_result = (^ln -s $source $target | complete)
                                if $link_result.exit_code == 0 {
                                    print $"[nurc] Linked ($target) -> ($source)"
                                } else {
                                    let reason = ($link_result.stderr | str trim)
                                    print -e $"[nurc] Could not link ($target) -> ($source): ($reason)"
                                    if $moved.moved and (($target | path type | default "") == "") {
                                        try {
                                            mv $moved.backup $target
                                            print $"[nurc] Restored ($target) from ($moved.backup)"
                                        } catch {
                                            print -e $"[nurc] Could not restore ($target) from ($moved.backup)"
                                        }
                                    }
                                }
                            }
                        } else {
                            print -e $"[nurc] Could not create directory ($parent)"
                        }
                    }
                }
            }

            let ssh_rc = ($config_root | path join "ssh-rc")
            if ($ssh_rc | path exists) {
                let chmod_result = (^chmod +x $ssh_rc | complete)
                if $chmod_result.exit_code != 0 {
                    print -e $"[nurc] Could not mark ($ssh_rc) executable"
                }
            }
        }
    }
}
