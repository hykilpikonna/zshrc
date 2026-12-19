# Cross-platform installer for the zshrc Nushell rc.
#
# Usage:
#   nu -n install-nushell.nu              # install/update the autoload stub
#   nu -n install-nushell.nu --uninstall  # remove the managed autoload stub
#
# The stub lives in Nushell's user autoload directory (for example
# ~/.config/nushell/autoload/zshrc.nu on Linux, or
# %APPDATA%\nushell\autoload\zshrc.nu on Windows) and sources this checkout's
# nushell/rc.nu. It uses only user paths and never requires admin privileges.

const __nushell_marker = "# zshrc Nushell rc autoload stub; managed by install-nushell.nu"
const __nushell_self = path self

def __nushell_fail [message: string] {
    print --stderr $message
    exit 1
}

def __nushell_quote [value: string] {
    $value
    | to nuon
    | str replace -a (char newline) '\n'
    | str replace -a (char cr) '\r'
    | str replace -a (char tab) '\t'
}

def __nushell_write_atomic [path: string, content: string] {
    let tmp = ($path + ".tmp." + ($nu.pid | into string))
    try {
        $content | save --force $tmp
        mv --force $tmp $path | ignore
    } catch {|err|
        try { rm -f $tmp } catch {}
        __nushell_fail $"Failed to write ($path): ($err.msg?)"
    }
}

def __nushell_uninstall [stub_path: string] {
    if not ($stub_path | path exists) {
        print $"Nushell rc is not installed: ($stub_path)"
        return
    }
    if (($stub_path | path type) != "file") {
        __nushell_fail $"Refusing to remove non-file path: ($stub_path)"
    }

    let existing = (try { open --raw $stub_path } catch { null })
    if (($existing | describe) != "string") {
        __nushell_fail $"Refusing to remove unreadable file: ($stub_path)"
    }
    if not ($existing | str starts-with $__nushell_marker) {
        __nushell_fail $"Refusing to remove unmanaged file: ($stub_path)"
    }

    rm -f $stub_path
    print $"Uninstalled Nushell rc autoload stub: ($stub_path)"
}

def main [--uninstall (-u)] {
    let repo_root = ($__nushell_self | path expand | path dirname)
    let rc_path = ($repo_root | path join "nushell" "rc.nu")
    let autoload_dir = ($nu.default-config-dir | path join "autoload")
    let stub_path = ($autoload_dir | path join "zshrc.nu")

    if $uninstall {
        __nushell_uninstall $stub_path
        return
    }

    if not ($rc_path | path exists) or (($rc_path | path type) != "file") {
        __nushell_fail $"Nushell rc not found: ($rc_path)"
    }
    if ($autoload_dir | path exists) and (($autoload_dir | path type) != "dir") {
        __nushell_fail $"Cannot create autoload directory; path exists and is not a directory: ($autoload_dir)"
    }
    try {
        mkdir $autoload_dir
    } catch {|err|
        __nushell_fail $"Failed to create autoload directory ($autoload_dir): ($err.msg?)"
    }

    let quoted_rc = (__nushell_quote $rc_path)
    let new_content = ($__nushell_marker + "\n" + "source " + $quoted_rc + "\n")

    if ($stub_path | path exists) {
        if (($stub_path | path type) != "file") {
            __nushell_fail $"Refusing to overwrite non-file path: ($stub_path)"
        }
        let existing = (try { open --raw $stub_path } catch { null })
        if (($existing | describe) != "string") {
            __nushell_fail $"Refusing to overwrite unreadable file: ($stub_path)"
        }
        if $existing == $new_content {
            print $"Nushell rc already installed: ($stub_path)"
            return
        }
        if not ($existing | str starts-with $__nushell_marker) {
            __nushell_fail $"Refusing to overwrite unmanaged file: ($stub_path)"
        }
        __nushell_write_atomic $stub_path $new_content
        print $"Updated Nushell rc autoload stub: ($stub_path)"
    } else {
        __nushell_write_atomic $stub_path $new_content
        print $"Installed Nushell rc autoload stub: ($stub_path)"
    }
}
