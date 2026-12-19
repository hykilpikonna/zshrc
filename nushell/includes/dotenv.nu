# Automatic dotenv sourcing and un-sourcing (direnv-like) for Nushell.
#
# Mirrors the fish implementation:
#   - dotenv-auto {on|off|status} is persisted across sessions
#   - the nearest .env from the current directory upward is loaded
#   - leaving the directory or deleting/editing the file unloads/reloads it
#   - pre-existing variables keep their original typed values and are restored
#   - newly added variables are removed on unload

def __nurc_dotenv_is_windows [] {
    (($nu.os-info.family? | default "") == "windows") or (($nu.os-info.name? | default "") == "windows")
}

def __nurc_dotenv_normalize_key [key: string] {
    if (__nurc_dotenv_is_windows) and (($key | str lowercase) == "path") {
        "PATH"
    } else {
        $key
    }
}

def __nurc_dotenv_env_key [name: string] {
    if $name in $env {
        return $name
    }
    if (__nurc_dotenv_is_windows) {
        let needle = ($name | str lowercase)
        for col in ($env | columns) {
            if ($col | str lowercase) == $needle {
                return $col
            }
        }
    }
    ""
}

def __nurc_dotenv_track_key [key: string] {
    if (__nurc_dotenv_is_windows) {
        $key | str uppercase
    } else {
        $key
    }
}

def __nurc_dotenv_path_sep [] {
    char esep
}

def __nurc_dotenv_get_state [] {
    if "__NURC_DOTENV_STATE" in $env {
        $env.__NURC_DOTENV_STATE
    } else {
        {
            auto: "on"
            active_file: ""
            active_mtime: null
            added: []
            modified: []
            last_pwd: ""
            hooks_installed: false
        }
    }
}

def __nurc_dotenv_state_file [] {
    let dir = ($nu.default-config-dir? | default "")
    if ($dir | is-empty) {
        ""
    } else {
        $dir | path join "zshrc-dotenv-auto"
    }
}

def __nurc_dotenv_read_persisted_auto [] {
    let file = (__nurc_dotenv_state_file)
    if ($file | is-empty) {
        return ""
    }
    if not ($file | path exists) {
        return ""
    }
    let raw = (try { open --raw $file } catch { "" })
    let value = ($raw | str trim)
    if $value == "on" or $value == "off" {
        return $value
    }
    ""
}

def __nurc_dotenv_write_persisted_auto [value: string] {
    let file = (__nurc_dotenv_state_file)
    if ($file | is-empty) {
        return
    }
    try {
        $value | save --force $file
    } catch {
        # Persistence must never break shell startup or explicit toggles.
    }
}

def __nurc_dotenv_resolve_file [target: string, depth: int] {
    if $depth > 8 {
        return ""
    }
    let kind = (try { $target | path type } catch { null })
    if ($kind == "file") {
        return $target
    }
    if ($kind != "symlink") {
        return ""
    }
    let rec = (try { ls -l $target | get 0 } catch { null })
    if ($rec == null) {
        return ""
    }
    let link_target = ($rec.target? | default null)
    if ($link_target == null) {
        return ""
    }
    let next = (($target | path dirname) | path join $link_target)
    __nurc_dotenv_resolve_file $next ($depth + 1)
}

def __nurc_dotenv_is_file [target: string] {
    (__nurc_dotenv_resolve_file $target 0) != ""
}

def __nurc_dotenv_get_mtime [target: string] {
    let actual = (__nurc_dotenv_resolve_file $target 0)
    if ($actual | is-empty) {
        return null
    }
    let rec = (try { ls -l $actual | get 0 } catch { null })
    if ($rec == null) {
        return null
    }
    try { $rec.modified } catch { null }
}

def __nurc_dotenv_display_path [target: string] {
    let home = ($nu.home-dir? | default "")
    if ($home | is-empty) {
        return $target
    }
    if $target == $home {
        return "~"
    }
    let home_len = ($home | str length)
    for sep in [("/") ("\\")] {
        let prefix = ($home + $sep)
        if ($target | str starts-with $prefix) {
            return ("~" + ($target | str substring $home_len..))
        }
    }
    $target
}

def __nurc_dotenv_is_quiet [] {
    for name in [NURC_DOTENV_QUIET DOTENV_QUIET ZSHRC_DOTENV_QUIET FISHRC_DOTENV_QUIET] {
        if $name in $env {
            let value = ($env | get $name)
            if ($value == 1) or ($value == "1") {
                return true
            }
        }
    }
    false
}

def __nurc_dotenv_log [message: string] {
    if (__nurc_dotenv_is_quiet) {
        return
    }
    print $message
}

def __nurc_dotenv_env_to_string [value: any, sep: string] {
    if ($value == null) {
        return ""
    }
    let kind = ($value | describe)
    if ($kind == "nothing") {
        return ""
    }
    if ($kind == "string") {
        return $value
    }
    if ($kind | str starts-with "list") {
        return ($value | each {|item| __nurc_dotenv_env_to_string $item $sep} | str join $sep)
    }
    try {
        $value | into string
    } catch {
        try { $value | to nuon } catch { "" }
    }
}

def __nurc_dotenv_env_value [name: string, sep: string] {
    let key = (__nurc_dotenv_env_key (__nurc_dotenv_normalize_key $name))
    if ($key | is-empty) {
        return ""
    }
    __nurc_dotenv_env_to_string ($env | get $key) $sep
}

def __nurc_dotenv_expand [value: string, sep: string] {
    if not ($value | str contains '$') {
        return $value
    }
    $value | str replace --all --regex '\$(?:\{(?<braced>[A-Za-z_][A-Za-z0-9_]*)\}|(?<plain>[A-Za-z_][A-Za-z0-9_]*))' {|braced, plain|
        let name = if ($braced | is-not-empty) { $braced } else { $plain }
        __nurc_dotenv_env_value $name $sep
    }
}

def __nurc_dotenv_parse_value [raw: string] {
    let val = ($raw | str trim)
    if ($val | is-empty) {
        return ""
    }
    let double_quoted = ($val | parse --regex '^"(?<v>.*?)"\s*(?:#.*)?$')
    if ($double_quoted | is-not-empty) {
        return ($double_quoted | get 0 | get v)
    }
    let single_quoted = ($val | parse --regex "^'(?<v>.*?)'\\s*(?:#.*)?$")
    if ($single_quoted | is-not-empty) {
        return ($single_quoted | get 0 | get v)
    }
    let unquoted = ($val | str replace --regex '\s+#.*$' '')
    $unquoted | str trim
}

def __nurc_dotenv_find [] {
    let home = ($nu.home-dir? | default "")
    mut dir = ($env.PWD? | default "")
    if ($dir | is-empty) {
        return ""
    }
    loop {
        let candidate = ($dir | path join ".env")
        if (__nurc_dotenv_is_file $candidate) {
            return $candidate
        }
        if $dir == $home {
            break
        }
        let parent = ($dir | path dirname)
        if ($parent | is-empty) {
            break
        }
        if $parent == $dir {
            break
        }
        $dir = $parent
    }
    ""
}

def --env __nurc_dotenv_init [] {
    if "__NURC_DOTENV_STATE" in $env {
        return
    }
    let persisted = (__nurc_dotenv_read_persisted_auto)
    let auto = if $persisted == "on" or $persisted == "off" { $persisted } else { "on" }
    $env.__NURC_DOTENV_STATE = {
        auto: $auto
        active_file: ""
        active_mtime: null
        added: []
        modified: []
        last_pwd: ($env.PWD? | default "")
        hooks_installed: false
    }
}

def --env __nurc_dotenv_unload [] {
    let state = (__nurc_dotenv_get_state)
    let old_file = $state.active_file
    if ($old_file | is-empty) {
        return
    }

    for name in $state.added {
        let actual = (__nurc_dotenv_env_key $name)
        if ($actual | is-empty) {
            hide-env --ignore-errors $name
        } else {
            hide-env --ignore-errors $actual
        }
    }
    for entry in $state.modified {
        if (__nurc_dotenv_normalize_key $entry.name) == "PATH" {
            $env.PATH = $entry.value
        } else {
            load-env { ($entry.name): $entry.value }
        }
    }

    $env.__NURC_DOTENV_STATE = ($env.__NURC_DOTENV_STATE
        | upsert active_file ""
        | upsert active_mtime null
        | upsert added []
        | upsert modified [])

    let display = (__nurc_dotenv_display_path $old_file)
    __nurc_dotenv_log $"[dotenv] Unloaded ($display)"
}

def --env __nurc_dotenv_load [target_file: string] {
    if not (__nurc_dotenv_is_file $target_file) {
        let current = (__nurc_dotenv_get_state)
        if $current.active_file == $target_file and ($current.active_file | is-not-empty) {
            __nurc_dotenv_unload
        }
        return
    }
    let raw_content = (try { open --raw $target_file } catch { null })
    if $raw_content == null {
        let current = (__nurc_dotenv_get_state)
        if ($current.active_file | is-not-empty) {
            __nurc_dotenv_unload
        }
        return
    }
    let content = ($raw_content | str replace --regex "^\u{feff}" "")

    __nurc_dotenv_unload

    let sep = (__nurc_dotenv_path_sep)
    mut added = []
    mut modified = []
    mut seen = []

    for raw_line in ($content | lines) {
        let line = ($raw_line | str trim)
        if ($line | is-empty) {
            continue
        }
        if ($line | str starts-with "#") {
            continue
        }
        let parsed = ($line | parse --regex '^(?:export\s+)?(?<key>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?<value>.*)$')
        if ($parsed | is-empty) {
            continue
        }
        let rec = ($parsed | get 0)
        let key = (__nurc_dotenv_normalize_key $rec.key)
        let parsed_value = (__nurc_dotenv_parse_value $rec.value)
        let value = (__nurc_dotenv_expand $parsed_value $sep)
        let track_key = (__nurc_dotenv_track_key $key)
        let existing_key = (__nurc_dotenv_env_key $key)

        if not ($track_key in $seen) {
            if ($existing_key | is-not-empty) {
                $modified = ($modified | append { name: $existing_key, value: ($env | get $existing_key) })
            } else {
                $added = ($added | append $key)
            }
            $seen = ($seen | append $track_key)
        }

        if $key == "PATH" {
            $env.PATH = ($value | split row $sep)
        } else {
            let set_key = if ($existing_key | is-empty) { $key } else { $existing_key }
            load-env { ($set_key): $value }
        }
    }

    let mtime = (__nurc_dotenv_get_mtime $target_file)
    let pwd = ($env.PWD? | default "")
    $env.__NURC_DOTENV_STATE = ($env.__NURC_DOTENV_STATE
        | upsert active_file $target_file
        | upsert active_mtime $mtime
        | upsert added $added
        | upsert modified $modified
        | upsert last_pwd $pwd)

    let display = (__nurc_dotenv_display_path $target_file)
    __nurc_dotenv_log $"[dotenv] Loaded ($display)"
}

def --env __nurc_dotenv_update [] {
    let state = (__nurc_dotenv_get_state)
    if $state.auto != "on" {
        if ($state.active_file | is-not-empty) {
            __nurc_dotenv_unload
        }
        return
    }

    let pwd = ($env.PWD? | default "")
    $env.__NURC_DOTENV_STATE = ($env.__NURC_DOTENV_STATE | upsert last_pwd $pwd)

    let found = (__nurc_dotenv_find)
    if ($found | is-not-empty) {
        let current_mtime = (__nurc_dotenv_get_mtime $found)
        if ($found != $state.active_file) or ($current_mtime != $state.active_mtime) {
            __nurc_dotenv_load $found
        }
    } else if ($state.active_file | is-not-empty) {
        __nurc_dotenv_unload
    }
}

def --env __nurc_dotenv_on_prompt [] {
    __nurc_dotenv_update
}

def --env __nurc_dotenv_on_pwd [] {
    let state = (__nurc_dotenv_get_state)
    let pwd = ($env.PWD? | default "")
    if $pwd != $state.last_pwd {
        __nurc_dotenv_update
    }
}

def --env __nurc_dotenv_install_hooks [] {
    let state = (__nurc_dotenv_get_state)
    if $state.hooks_installed {
        return
    }
    let config = ($env.config? | default {})
    let hooks = ($config.hooks? | default {})

    let pre_prompt = ($hooks.pre_prompt? | default [])
    let new_pre_prompt = ($pre_prompt | append {|| __nurc_dotenv_on_prompt })

    let env_change = ($hooks.env_change? | default {})
    let pwd_hooks = ($env_change.PWD? | default [])
    let new_pwd_hooks = ($pwd_hooks | append {|before, after| __nurc_dotenv_on_pwd })
    let new_env_change = ($env_change | upsert PWD $new_pwd_hooks)

    let new_hooks = ($hooks
        | upsert pre_prompt $new_pre_prompt
        | upsert env_change $new_env_change)
    $env.config = ($config | upsert hooks $new_hooks)
    $env.__NURC_DOTENV_STATE = ($env.__NURC_DOTENV_STATE | upsert hooks_installed true)
}

def __nurc_dotenv_print_status [] {
    let state = (__nurc_dotenv_get_state)
    if $state.auto == "on" {
        if ($state.active_file | is-not-empty) {
            print ("[dotenv] Auto dotenv: on (active: " + $state.active_file + ")")
        } else {
            print "[dotenv] Auto dotenv: on (no active .env)"
        }
    } else {
        print "[dotenv] Auto dotenv: off"
    }
}

def --env dotenv-auto [...args: string] {
    if ($args | is-empty) {
        let state = (__nurc_dotenv_get_state)
        print $"dotenv-auto ($state.auto)"
        return
    }
    let action = ($args | get 0)
    if $action == "on" {
        $env.__NURC_DOTENV_STATE = ($env.__NURC_DOTENV_STATE | upsert auto "on")
        __nurc_dotenv_write_persisted_auto "on"
        __nurc_dotenv_update
        print "[dotenv] Automatic .env sourcing enabled."
    } else if $action == "off" {
        $env.__NURC_DOTENV_STATE = ($env.__NURC_DOTENV_STATE | upsert auto "off")
        __nurc_dotenv_write_persisted_auto "off"
        __nurc_dotenv_unload
        print "[dotenv] Automatic .env sourcing disabled."
    } else if $action == "status" {
        __nurc_dotenv_print_status
    } else {
        print "Usage: dotenv-auto {on|off|status}"
    }
}

def --env dotenv [...args: string] {
    let action = if ($args | is-empty) { "status" } else { $args | get 0 }
    if $action == "reload" {
        let state = (__nurc_dotenv_get_state)
        let active = $state.active_file
        if ($active | is-not-empty) {
            if (__nurc_dotenv_is_file $active) {
                __nurc_dotenv_load $active
            } else {
                __nurc_dotenv_unload
            }
        } else {
            __nurc_dotenv_update
        }
    } else if $action == "unload" {
        __nurc_dotenv_unload
    } else if $action == "status" or $action == "on" or $action == "off" {
        dotenv-auto $action
    } else {
        print "Usage: dotenv {status|reload|unload|on|off}"
    }
}

__nurc_dotenv_init

if $nu.is-interactive {
    __nurc_dotenv_install_hooks
    __nurc_dotenv_update
}
