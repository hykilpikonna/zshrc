# Core environment setup and shared helpers for the zshrc Nushell rc.
# Sourced by nushell/rc.nu before the other includes.

$env.LANG = "en_US.UTF-8"
$env.LC_ALL = "en_US.UTF-8"

let __nurc_core_dir = ($env.FILE_PWD? | default ($env.CURRENT_FILE? | path dirname))
let __nurc_dir = ($__nurc_core_dir | path expand --no-symlink | path dirname)
$env.NURC_DIR = $__nurc_dir
$env.ZSHRC_ROOT = ($__nurc_dir | path dirname)

if (($env.SCR? | default "" | is-empty)) {
    $env.SCR = ($env.ZSHRC_ROOT | path join "scripts")
} else {
    $env.SCR = ($env.SCR | path expand --no-symlink)
}

if (($env.BASEDIR? | default "" | is-empty)) {
    $env.BASEDIR = $env.ZSHRC_ROOT
} else {
    $env.BASEDIR = ($env.BASEDIR | path expand --no-symlink)
}

# Return true when an external command is available on PATH.
def has [name: string]: nothing -> bool {
    if ($name | is-empty) {
        return false
    }

    try {
        let matches = (which --all $name)
        not ($matches | where {|row| $row.type == "external" } | is-empty)
    } catch {
        false
    }
}

def --env __nurc_prepend_path [dirs: list<string>] {
    let existing = ($env.PATH? | default [])
    mut current = if ($existing | describe) == "string" {
        $existing | split row (char esep)
    } else {
        $existing
    }

    for dir in $dirs {
        if (($dir | path exists) and (($dir | path type) == "dir")) {
            let normalized = ($dir | path expand --no-symlink)
            if not ($normalized in $current) {
                $current = [$normalized] ++ $current
            }
        }
    }

    $env.PATH = $current
}

mut __nurc_path_dirs = [
    ($env.SCR | path join "bin")
    ($nu.home-dir | path join ".local" "bin")
    ($nu.home-dir | path join ".bun" "bin")
    ($nu.home-dir | path join ".cargo" "bin")
]

if (($nu.os-info.name == "linux") and ($nu.os-info.arch == "x86_64")) {
    $__nurc_path_dirs = $__nurc_path_dirs ++ [($env.SCR | path join "bin" "linux-x64")]
}

if ($nu.os-info.name == "windows") {
    $__nurc_path_dirs = $__nurc_path_dirs ++ [
        ($nu.home-dir | path join "AppData" "Roaming" "Python" "Python39" "Scripts")
        ($nu.home-dir | path join "AppData" "Roaming" "npm")
        ($nu.home-dir | path join "AppData" "Local" "Yarn" "bin")
        "C:\\Programs\\bin"
    ]
}

__nurc_prepend_path $__nurc_path_dirs

if ($nu.os-info.name != "windows") {
    let current_path = ($env.PATH | default [])
    if not ("." in $current_path) {
        $env.PATH = ($current_path | append ".")
    }
}
