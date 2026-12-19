# Command aliases, modern replacements, platform helpers, and utility functions.
# Sourced by nushell/rc.nu after core.nu. All definitions are top-level.

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

def __nurc_cmd_ext_path [name: string] {
    try {
        let rows = (which --all $name | where {|row| $row.type == "external" })
        if ($rows | is-empty) {
            ""
        } else {
            ($rows | first | get path)
        }
    } catch {
        ""
    }
}

def __nurc_cmd_is_arch [] {
    ($nu.os-info.name != "windows") and ("/etc/arch-release" | path exists)
}

def --env __nurc_cmd_prepend_path [dirs: list<string>] {
    let existing = ($env.PATH? | default [])
    mut current = if ($existing | describe) == "string" {
        $existing | split row (char esep)
    } else {
        $existing
    }
    for dir in $dirs {
        if ($dir | path exists) and (($dir | path type) == "dir") {
            let normalized = ($dir | path expand --no-symlink)
            if not ($normalized in $current) {
                $current = [$normalized] ++ $current
            }
        }
    }
    $env.PATH = $current
}

# Fish-compatible sudo wrapper. Resolves external binaries in the user PATH and
# forwards argv as a list (never a constructed shell string). Nushell custom
# commands cannot be serialized into a root shell safely, so those fall back to
# plain sudo argv forwarding. Windows uses forward argv unchanged.
def --wrapped sudo [...args: string] {
    if (($nu.os-info.name == "windows") or ($args | is-empty)) {
        ^sudo ...$args
        return
    }

    let total = ($args | length)
    mut idx = 0
    mut stop = false
    while ($idx < $total) and (not $stop) {
        let arg = ($args | get $idx)
        if $arg == "--" {
            $idx = $idx + 1
            $stop = true
        } else if ($arg in ["-u" "-g" "-p" "-h" "-C" "-c" "-T" "-R"]) {
            $idx = $idx + 2
        } else if ($arg | str starts-with "-") {
            $idx = $idx + 1
        } else {
            $stop = true
        }
    }

    if ($idx >= $total) {
        ^sudo ...$args
        return
    }

    let cmd = ($args | get $idx)
    if $cmd == "sudo" {
        ^sudo ...$args
        return
    }

    let sudo_flags = if $idx > 0 { $args | take $idx } else { [] }
    let target_args = if ($idx + 1) < $total { $args | skip ($idx + 1) } else { [] }
    let full_bin = (__nurc_cmd_ext_path $cmd)
    if (($full_bin | is-not-empty) and ($full_bin | path exists)) {
        let path_value = ($env.PATH? | default [] | str join (char esep))
        ^sudo ...$sudo_flags env $"PATH=($path_value)" $full_bin ...$target_args
        return
    }

    ^sudo ...$args
}

def --wrapped __nurc_cmd_as_root [...args: string] {
    if ($nu.os-info.name == "windows") or (is-admin) {
        run-external ...$args
    } else if (has sudo) {
        sudo ...$args
    } else {
        run-external ...$args
    }
}

def --wrapped please [...args: string] {
    sudo ...$args
}

# ---------------------------------------------------------------------------
# Modern replacements (builtins such as ls/du/open/rm are intentionally kept)
# ---------------------------------------------------------------------------

def __nurc_cmd_modern_entry [name: string] {
    let map = ($env.NURC_MODERN_OVERRIDES? | default {})
    $map | get -o $name
}

def __nurc_cmd_modern_run [
    orig: string,
    new_cmd: string,
    old_cmd: string,
    old_prefix: list<string>,
    new_prefix: list<string>,
    args: list<string>,
] {
    let row = (__nurc_cmd_modern_entry $orig)
    let target = if ($row == null) { $new_cmd } else { $row.new_cmd }
    let target_prefix = if ($row == null) { $new_prefix } else { $row.new_prefix }
    let fallback = if ($row == null) { $old_cmd } else { $row.old_cmd }
    let fallback_prefix = if ($row == null) { $old_prefix } else { $row.old_prefix }

    if (has $target) {
        run-external $target ...$target_prefix ...$args
    } else {
        run-external $fallback ...$fallback_prefix ...$args
    }
}

def __nurc_cmd_words [value] {
    if ($value == null) {
        []
    } else if ((($value | describe) | str starts-with "list")) {
        ($value | each {|item| $item | into string })
    } else {
        let text = ($value | into string | str trim)
        if ($text == "") {
            []
        } else {
            ($text | split row " " | where {|part| $part | is-not-empty })
        }
    }
}

# Runtime-configurable modern replacement. Nushell cannot define new named
# commands at runtime, so this configures the static wrappers below and refuses
# to shadow builtins.
def --env modern-replace [...args] {
    if (($args | length) < 2) {
        error make {msg: "Usage: modern-replace <original> <replacement> [original-args] [replacement-args]"}
    }
    let orig = ($args | get 0 | into string)
    let repl = ($args | get 1 | into string)
    let raw = (try { which $orig } catch { [] })
    let hits = ($raw | where {|row| ($row.type == "built-in") or ($row.type == "keyword")})
    if not ($hits | is-empty) {
        error make {msg: $"modern-replace refuses to shadow built-in ($orig)."}
    }
    let known = [df cat man top nano curl pacman vi vim code]
    if not ($orig in $known) {
        error make {msg: $"modern-replace cannot define a new Nushell command for ($orig)."}
    }

    let old_words = if (($args | length) > 2) { __nurc_cmd_words ($args | get 2) } else { [] }
    let new_words = if (($args | length) > 3) { __nurc_cmd_words ($args | get 3) } else { [] }
    let old_cmd = if ($old_words | is-empty) { $orig } else { $old_words | first }
    let old_prefix = if ($old_words | is-empty) { [] } else { $old_words | skip 1 }
    let new_cmd = if ($new_words | is-empty) { $repl } else { $new_words | first }
    let new_prefix = if ($new_words | is-empty) { [] } else { $new_words | skip 1 }
    let entry = {
        new_cmd: $new_cmd
        new_prefix: $new_prefix
        old_cmd: $old_cmd
        old_prefix: $old_prefix
    }
    let current = ($env.NURC_MODERN_OVERRIDES? | default {})
    $env.NURC_MODERN_OVERRIDES = ($current | upsert $orig $entry)
}

def --wrapped df [...args: string] {
    __nurc_cmd_modern_run df duf df [-h] [] $args
}
def --wrapped cat [...args: string] {
    __nurc_cmd_modern_run cat bat cat [] [] $args
}
def --wrapped man [...args: string] {
    __nurc_cmd_modern_run man tldr man [] [] $args
}
def --wrapped top [...args: string] {
    __nurc_cmd_modern_run top btop top [] [] $args
}
def --wrapped nano [...args: string] {
    __nurc_cmd_modern_run nano micro nano [] [] $args
}
def --wrapped curl [...args: string] {
    __nurc_cmd_modern_run curl curlie curl [] [] $args
}
def --wrapped vi [...args: string] {
    __nurc_cmd_modern_run vi nvim vi [] [] $args
}
def --wrapped vim [...args: string] {
    __nurc_cmd_modern_run vim nvim vim [] [] $args
}
def --wrapped code [...args: string] {
    __nurc_cmd_modern_run code visual-studio-code-electron code [] [] $args
}
def --wrapped pacman [...args: string] {
    let row = (__nurc_cmd_modern_entry pacman)
    if ($row == null) {
        if (has paru) {
            ^paru --color always ...$args
        } else {
            __nurc_cmd_as_root pacman --color always ...$args
        }
    } else {
        __nurc_cmd_modern_run pacman paru pacman [] [] $args
    }
}

# ---------------------------------------------------------------------------
# Docker (podman fallback, compose plugin fallback, root elevation on Unix)
# ---------------------------------------------------------------------------

def --wrapped __nurc_cmd_docker_run [...args: string] {
    if (has docker) {
        if ($nu.os-info.name == "windows") or (is-admin) {
            run-external docker ...$args
        } else if (has sudo) {
            sudo docker ...$args
        } else {
            run-external docker ...$args
        }
    } else if (has podman) {
        run-external podman ...$args
    } else {
        run-external docker ...$args
    }
}

def --wrapped docker [...args: string] {
    __nurc_cmd_docker_run ...$args
}

def --wrapped __nurc_cmd_docker_compose_run [...args: string] {
    if (not (has docker)) and (has podman) and (has podman-compose) {
        run-external podman-compose ...$args
    } else if ($nu.os-info.name == "windows") or (is-admin) {
        run-external docker-compose ...$args
    } else if (has sudo) {
        sudo docker-compose ...$args
    } else {
        run-external docker-compose ...$args
    }
}

def --wrapped docker-compose [...args: string] {
    __nurc_cmd_docker_compose_run ...$args
}

def --wrapped dc [...args: string] {
    if (has docker-compose) {
        __nurc_cmd_docker_compose_run ...$args
    } else {
        __nurc_cmd_docker_run compose ...$args
    }
}

def --wrapped docker-ip [...args: string] {
    if ($args | is-empty) {
        error make {msg: "Usage: docker-ip <container-name>"}
    }
    __nurc_cmd_docker_run inspect -f '{{range.NetworkSettings.Networks}}{{.IPAddress}}{{end}}' ...$args
}

def --wrapped dockers [...args: string] {
    __nurc_cmd_docker_run ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}" ...$args
}

def --wrapped docker-compose-path [...args: string] {
    if ($args | is-empty) {
        error make {msg: "Usage: docker-compose-path <container-name>"}
    }
    let container = ($args | first)
    let matches = (__nurc_cmd_docker_run inspect $container | lines | where {|line| $line | str contains "com.docker.compose.project.working_dir"})
    for line in $matches {
        print $line
    }
}

if ($nu.os-info.name != "windows") {
    let podman_sock = "/run/podman/podman.sock"
    if ($podman_sock | path exists) {
        let sock_kind = (try { $podman_sock | path type } catch { "" })
        let is_socket = if $sock_kind == "socket" {
            true
        } else if $sock_kind == "symlink" {
            try { (($podman_sock | path expand) | path type) == "socket" } catch { false }
        } else {
            false
        }
        if $is_socket {
            $env.DOCKER_HOST = "unix:///run/podman/podman.sock"
        }
    }
}

# ---------------------------------------------------------------------------
# Aliases (Nu builtins like ls/open/rm/du/mkdir are never shadowed)
# ---------------------------------------------------------------------------

def --wrapped ll [...args: string] {
    if (has eza) {
        ^eza -l ...$args
    } else {
        ls -l ...$args
    }
}
alias l = ll

def --wrapped lla [...args: string] {
    if (has eza) {
        ^eza -la ...$args
    } else {
        ls -l -a ...$args
    }
}

def --wrapped llg [...args: string] {
    if (has eza) {
        ^eza -l --git --git-repos ...$args
    } else {
        ls -l ...$args
    }
}

alias mkdirs = mkdir
alias grep = ^grep --color=auto
alias ip = ^ip -c -h -p
alias ipa = ^ip -br a

def --wrapped ports [...args: string] {
    if ($nu.os-info.name == "windows") {
        if (has netstat) {
            let matches = (^netstat -ano | lines | where {|line| $line | str contains -i "listen"})
            for line in $matches {
                print $line
            }
        } else if (has ss) {
            ^ss -tulpn
        } else {
            error make {msg: "Neither ss nor netstat is available."}
        }
    } else if (has ss) {
        ^ss -tulpn
    } else if (has netstat) {
        let matches = (^netstat -tulpn | lines | where {|line| $line | str contains -i "listen"})
        for line in $matches {
            print $line
        }
    } else {
        error make {msg: "Neither ss nor netstat is available."}
    }
}

def --wrapped suports [...args: string] {
    if $nu.os-info.name == "windows" {
        ports
    } else if (has ss) {
        __nurc_cmd_as_root ss -tulpn
    } else if (has netstat) {
        let matches = (__nurc_cmd_as_root netstat -tulpn | lines | where {|line| $line | str contains -i "listen"})
        for line in $matches {
            print $line
        }
    } else {
        error make {msg: "Neither ss nor netstat is available."}
    }
}

def --wrapped findtxt [...args: string] {
    if ($args | is-empty) {
        error make {msg: "Usage: findtxt <pattern>"}
    }
    let pattern = ($args | str join " ")
    let root = if $nu.os-info.name == "windows" {
        (($env.SystemDrive? | default "C:") + "\\")
    } else {
        "/"
    }
    if (has rg) {
        ^rg -n --no-messages -- $pattern $root
    } else if (has grep) {
        ^grep -IHrnws -s -e $pattern $root
    } else {
        error make {msg: "Neither rg nor grep is available."}
    }
}

alias clr = clear
alias ffmpeg = ^ffmpeg -hide_banner
alias ffprobe = ^ffprobe -hide_banner
alias cpu-temp = ^s-tui
alias tmuxs = ^tmux new-session -s
alias tmuxr = ^tmux attach-session -t
alias tmuxl = ^tmux list-sessions
alias adblan-start = ^adb tcpip 16523
alias catt = echo "🐱"

def --wrapped __nurc_cmd_sandbox_run [name: string, flag: string, ...args: string] {
    let enabled = (($env.IS_SANDBOX? | default "") == "1")
    if $enabled {
        run-external $name $flag ...$args
    } else {
        run-external $name ...$args
    }
}

def --wrapped codex [...args: string] {
    __nurc_cmd_sandbox_run codex "--dangerously-bypass-approvals-and-sandbox" ...$args
}
def --wrapped claude [...args: string] {
    __nurc_cmd_sandbox_run claude "--dangerously-skip-permissions" ...$args
}
def --wrapped agy [...args: string] {
    __nurc_cmd_sandbox_run agy "--dangerously-skip-permissions" ...$args
}
def --wrapped opencode [...args: string] {
    __nurc_cmd_sandbox_run opencode "--yolo" ...$args
}

def --wrapped ts [...args: string] {
    __nurc_cmd_as_root tailscale ...$args
}

def --wrapped ts-install [...args: string] {
    if $nu.os-info.name == "windows" {
        error make {msg: "ts-install is only available on Unix."}
    }
    ^curl -fsSL https://tailscale.com/install.sh | ^sh ...$args
}

def --wrapped visucode [...args: string] {
    if $nu.os-info.name == "windows" {
        error make {msg: "visucode is only available on Unix."}
    }
    ^env "EDITOR=code --wait" sudoedit ...$args
}

def --wrapped gpu-temp [...args: string] {
    if not (has gpustat) {
        error make {msg: "gpustat is not installed."}
    }
    while true {
        sleep 1sec
        clear
        ^gpustat
    }
}

def --wrapped ipv4 [...args: string] {
    let matches = (^curl https://1.0.0.1/cdn-cgi/trace -4 | lines | where {|line| $line | str contains "ip"})
    for line in $matches {
        print $line
    }
}

def --wrapped ipv6 [...args: string] {
    let matches = (^curl 'https://[2606:4700:4700::1111]/cdn-cgi/trace' -6 | lines | where {|line| $line | str contains "ip"})
    for line in $matches {
        print $line
    }
}

def --wrapped compress-json [...args: string] {
    let files = (glob "**/*.json" | where {|path| (try { ($path | path type) == "file" } catch { false })})
    for file in $files {
        ^zstd -z -19 -v -f --rm $file
    }
}

def --wrapped dotclean [...args: string] {
    let targets = ((glob "**/.DS_Store") ++ (glob "**/._*"))
    for path in $targets {
        if ($path | path exists) {
            rm --permanent --force $path
            print $path
        }
    }
}

def --wrapped mkfs.fat32 [...args: string] {
    __nurc_cmd_as_root mkfs.fat -F 32 ...$args
}

def --wrapped xcp [...args: string] {
    ^rsync -aviHAXKhS --one-file-system --partial --info=progress2 --atimes --open-noatime --delete '--exclude=*~' '--exclude=__pycache__' ...$args
}
def --wrapped xcpz [...args: string] {
    ^rsync -aviHAXKhS --one-file-system --partial --info=progress2 --atimes --open-noatime --delete '--exclude=*~' '--exclude=__pycache__' --compress-choice=zstd --compress-level=3 --checksum-choice=xxh3 ...$args
}
def --wrapped xmv [...args: string] {
    ^rsync -aviHAXKhS --one-file-system --partial --info=progress2 --atimes --open-noatime --delete '--exclude=*~' '--exclude=__pycache__' --remove-source-files ...$args
}
def --wrapped xmvz [...args: string] {
    ^rsync -aviHAXKhS --one-file-system --partial --info=progress2 --atimes --open-noatime --delete '--exclude=*~' '--exclude=__pycache__' --compress-choice=zstd --compress-level=3 --checksum-choice=xxh3 --remove-source-files ...$args
}
def --wrapped rcp [...args: string] {
    ^rsync -avihS --partial --info=progress2 '--exclude=*~' '--exclude=__pycache__' ...$args
}
def --wrapped rcpz [...args: string] {
    ^rsync -avihS --partial --info=progress2 '--exclude=*~' '--exclude=__pycache__' --compress --compress-level=3 --checksum-choice=xxh3 ...$args
}
def --wrapped rmv [...args: string] {
    ^rsync -avihS --partial --info=progress2 '--exclude=*~' '--exclude=__pycache__' --remove-source-files ...$args
}
def --wrapped rmvz [...args: string] {
    ^rsync -avihS --partial --info=progress2 '--exclude=*~' '--exclude=__pycache__' --compress --compress-level=3 --checksum-choice=xxh3 --remove-source-files ...$args
}

def --wrapped colors [...args: string] {
    ^color '&000&111&222&333&444&555&666&777&888&999&aaa&bbb&ccc&ddd&eee&fff' ...$args
}

def --wrapped tar-kill-progress [...args: string] {
    ^watch -n 60 killall tar -SIGUSR1 ...$args
}

def --wrapped valgrin [...args: string] {
    ^valgrind --leak-check=full --show-leak-kinds=all --leak-resolution=med --track-origins=yes --vgdb=no ...$args
}

# Automatic root elevation for package/system tools. On Windows and when root,
# the command is forwarded as-is; no Unix sudo assumption is made on Windows.
def --wrapped sctl [...args: string] { __nurc_cmd_as_root systemctl ...$args }
def --wrapped jctl [...args: string] { __nurc_cmd_as_root journalctl ...$args }
alias sctlu = ^systemctl --user
alias jctlu = ^journalctl --user-unit
def --wrapped ufw [...args: string] { __nurc_cmd_as_root ufw ...$args }
def --wrapped nginx [...args: string] { __nurc_cmd_as_root nginx ...$args }
def --wrapped certbot [...args: string] { __nurc_cmd_as_root certbot ...$args }
def --wrapped apt [...args: string] { __nurc_cmd_as_root apt ...$args }
def --wrapped apt-get [...args: string] { __nurc_cmd_as_root apt-get ...$args }
def --wrapped aptitude [...args: string] { __nurc_cmd_as_root aptitude ...$args }
def --wrapped dpkg [...args: string] { __nurc_cmd_as_root dpkg ...$args }
def --wrapped dnf [...args: string] { __nurc_cmd_as_root dnf ...$args }
def --wrapped dnf5 [...args: string] { __nurc_cmd_as_root dnf5 ...$args }
def --wrapped microdnf [...args: string] { __nurc_cmd_as_root microdnf ...$args }
def --wrapped yum [...args: string] { __nurc_cmd_as_root yum ...$args }
def --wrapped zypper [...args: string] { __nurc_cmd_as_root zypper ...$args }
def --wrapped apk [...args: string] { __nurc_cmd_as_root apk ...$args }
def --wrapped opkg [...args: string] { __nurc_cmd_as_root opkg ...$args }
def --wrapped rpm [...args: string] { __nurc_cmd_as_root rpm ...$args }
def --wrapped emerge [...args: string] { __nurc_cmd_as_root emerge ...$args }
def --wrapped xbps-install [...args: string] { __nurc_cmd_as_root xbps-install ...$args }
def --wrapped xbps-remove [...args: string] { __nurc_cmd_as_root xbps-remove ...$args }
def --wrapped xbps-reconfigure [...args: string] { __nurc_cmd_as_root xbps-reconfigure ...$args }
def --wrapped eopkg [...args: string] { __nurc_cmd_as_root eopkg ...$args }
def --wrapped swupd [...args: string] { __nurc_cmd_as_root swupd ...$args }
def --wrapped slackpkg [...args: string] { __nurc_cmd_as_root slackpkg ...$args }
def --wrapped urpmi [...args: string] { __nurc_cmd_as_root urpmi ...$args }
def --wrapped urpme [...args: string] { __nurc_cmd_as_root urpme ...$args }

# ---------------------------------------------------------------------------
# Utility functions (ported from fish/functions.fish, excluding z/SSH agent)
# ---------------------------------------------------------------------------

def --env mkcd [dir?: string] {
    if ($dir == null) or (($dir | into string | str length) == 0) {
        error make {msg: "Usage: mkcd <directory>"}
    }
    let target = ($dir | into string)
    mkdir $target
    cd $target
}

def --env set-java [version?: string] {
    if ($version == null) or (($version | into string | str length) == 0) {
        error make {msg: "Usage: set-java <version>"}
    }
    let ver = ($version | into string)
    let roots = if $nu.os-info.name == "windows" {
        let base = ($env.ProgramFiles? | default "C:\\Program Files")
        [($base | path join "Java") ($base | path join "Eclipse Adoptium") ($base | path join "Microsoft")]
    } else {
        ["/usr/lib/jvm"]
    }

    mut matches = []
    for root in $roots {
        if ($root | path exists) {
            let entries = (try { ls $root } catch { [] })
            for entry in $entries {
                if $entry.type != "dir" {
                    continue
                }
                let name = ($entry.name | path basename)
                let matches_version = ($name | str contains $ver)
                let matches_kind = if $nu.os-info.name == "windows" {
                    ($name =~ '(?i)jdk|java')
                } else {
                    ($name =~ '(?i)jdk')
                }
                if $matches_version and $matches_kind {
                    let full = ($root | path join $name)
                    $matches = ($matches ++ [{name: $name, path: $full}])
                }
            }
        }
    }

    if ($matches | is-empty) {
        error make {msg: $"Error: Java version ($ver) not found."}
    }
    let chosen = ($matches | sort-by name | first | get path)
    $env.JAVA_HOME = $chosen
    __nurc_cmd_prepend_path [($chosen | path join "bin")]
}

def --wrapped upload-daisy [...args: string] {
    if ($args | is-empty) {
        error make {msg: "Usage: upload-daisy <file>"}
    }
    let file = ($args | str join " ")
    ^curl -u azalea -F ("path=@" + $file) 'https://daisy-ddns.hydev.org/upload?path=/'
}

def --env ttmp [...args: string] {
    let target = if $nu.os-info.name == "windows" {
        ($nu.temp-dir | path join "tmp")
    } else {
        "/tmp/tmp"
    }
    mkdir $target
    cd $target
}

if (has micro) {
    $env.EDITOR = "micro"
} else if (has nano) {
    $env.EDITOR = "nano"
}

if not ("GRADLE" in $env) {
    if (has gradle) {
        let gradle_bin = (__nurc_cmd_ext_path gradle)
        if ($gradle_bin | is-not-empty) {
            $env.GRADLE = $gradle_bin
        }
    }
}

def --wrapped gradle [...args: string] {
    let wrapper = if $nu.os-info.name == "windows" {
        ($env.PWD | path join "gradlew.bat")
    } else {
        ($env.PWD | path join "gradlew")
    }
    if ($wrapper | path exists) {
        run-external $wrapper ...$args
    } else if (("GRADLE" in $env) and (($env.GRADLE | into string | str length) > 0)) {
        run-external $env.GRADLE ...$args
    } else {
        error make {msg: "Neither gradle nor gradlew is found, please install it and restart Nushell."}
    }
}

def --wrapped 7z [...args: string] {
    mut command = ""
    for arg in $args {
        if $command == "" {
            if $arg == "--" {
                continue
            }
            if ($arg | str starts-with "-") {
                continue
            }
            $command = $arg
        }
    }
    if $command == "d" {
        error make {msg: "7z d is blocked. It does not stand for decompress, it stands for delete."}
    }
    ^7z ...$args
}

def __nurc_cmd_walk [dir: string] {
    let entries = (try { ls -a $dir } catch { [] })
    let rows = ($entries | each {|entry| {path: $entry.name, type: $entry.type} })
    mut out = $rows
    for row in $rows {
        if $row.type == "dir" {
            $out = ($out ++ (__nurc_cmd_walk $row.path))
        }
    }
    $out
}

def --wrapped reset-permissions-dangerous [...args: string] {
    if $nu.os-info.name == "windows" {
        error make {msg: "reset-permissions-dangerous is only available on Unix."}
    }
    if not (has chmod) {
        error make {msg: "chmod is required for reset-permissions-dangerous."}
    }
    let root = ($env.PWD | into string)
    __nurc_cmd_as_root chmod 755 $root
    let entries = (__nurc_cmd_walk $root)
    for entry in $entries {
        if $entry.type == "dir" {
            __nurc_cmd_as_root chmod 755 $entry.path
        } else if $entry.type == "file" {
            __nurc_cmd_as_root chmod 644 $entry.path
        }
    }
}

def --wrapped clean-empty-dir [...args: string] {
    let root = ($env.PWD | into string)
    let entries = (__nurc_cmd_walk $root)
    for entry in ($entries | reverse) {
        if $entry.type == "dir" {
            let children = (try { ls -a $entry.path } catch { [] })
            if ($children | is-empty) {
                rm --permanent $entry.path
                print $entry.path
            }
        }
    }
}

def --wrapped lisp [...args: string] {
    if ($args | is-empty) {
        error make {msg: "Usage: lisp <file>"}
    }
    let file = ($args | first)
    ^ros run --load $file --quit
}

def --wrapped adblan [...args: string] {
    if ($args | is-empty) {
        error make {msg: "Usage: adblan <host>"}
    }
    let host = ($args | first)
    ^adb connect ($host + ":16523")
}

def --wrapped addline [...args: string] {
    if (($args | length) < 2) {
        error make {msg: "Usage: addline <file> <line>"}
    }
    let file = ($args | get 0)
    let line = ($args | get 1)
    if ($file | path exists) {
        let existing = (try { open --raw $file | lines } catch { [] })
        if ($existing | any {|row| $row == $line}) {
            return
        }
    }
    ($line + (char nl)) | save --append $file
}

def --env --wrapped spushd [...args: string] {
    let stack = ($env.NURC_DIR_STACK? | default [])
    if ($args | is-empty) {
        if ($stack | is-empty) {
            error make {msg: "spushd: directory stack is empty"}
        }
        let target = ($stack | last)
        let rest = ($stack | take (($stack | length) - 1))
        let old = ($env.PWD | into string)
        cd $target
        $env.NURC_DIR_STACK = ($rest | append $old)
    } else {
        let target = ($args | first)
        let old = ($env.PWD | into string)
        cd $target
        $env.NURC_DIR_STACK = ($stack | append $old)
    }
}

def --env --wrapped spopd [...args: string] {
    if not ($args | is-empty) {
        error make {msg: "Usage: spopd"}
    }
    let stack = ($env.NURC_DIR_STACK? | default [])
    if ($stack | is-empty) {
        error make {msg: "spopd: directory stack is empty"}
    }
    let target = ($stack | last)
    cd $target
    $env.NURC_DIR_STACK = ($stack | take (($stack | length) - 1))
}

# ---------------------------------------------------------------------------
# Platform helpers (Arch Linux, mamba/pyenv, application aliases)
# ---------------------------------------------------------------------------

def --wrapped va-restart [...args: string] { sctl restart va ...$args }
def --wrapped va-log-all [...args: string] { jctl -u va --output cat ...$args }
def --wrapped va-log [...args: string] { va-log-all -f ...$args }
def --wrapped jctlog [...args: string] { jctl --output cat -f -u ...$args }

def --wrapped upgrade [...args: string] {
    if (has pacman) {
        __nurc_cmd_as_root pacman -Syu ...$args
    } else {
        run-external upgrade ...$args
    }
}

def --wrapped install [...args: string] {
    if (has pacman) {
        __nurc_cmd_as_root pacman -Sy ...$args
    } else {
        run-external install ...$args
    }
}

def --wrapped uninstall [...args: string] {
    if (has pacman) {
        __nurc_cmd_as_root pacman -Rsn ...$args
    } else {
        run-external uninstall ...$args
    }
}

def --wrapped list-unused [...args: string] {
    if (has pacman) {
        ^pacman -Qdtq ...$args
    } else {
        run-external list-unused ...$args
    }
}

def --wrapped gpg-init [...args: string] {
    if not (__nurc_cmd_is_arch) {
        error make {msg: "gpg-init is only configured on Arch Linux."}
    }
    let input = ("hi" + (char nl))
    $input | ^gpg --status-fd=2 -bsau E289FAC0DA92DD2B ...$args
}

def --wrapped ibus-init [...args: string] {
    if not (__nurc_cmd_is_arch) {
        error make {msg: "ibus-init is only configured on Arch Linux."}
    }
    ^ibus-daemon -drxR ...$args
}

def --wrapped autoremove [...args: string] {
    if not (__nurc_cmd_is_arch) {
        error make {msg: "autoremove is only configured on Arch Linux."}
    }
    ^yay -c ...$args
}

def --wrapped clean-cache [...args: string] {
    if not (__nurc_cmd_is_arch) {
        error make {msg: "clean-cache is only configured on Arch Linux."}
    }
    if (has yay) {
        ^yay -Sc --noconfirm
    }
    if (has pacman) {
        __nurc_cmd_as_root pacman -Sc --noconfirm
        __nurc_cmd_as_root rm -rf "/var/cache/pacman"
    }
    if (has paru) {
        let paru_cache = ($nu.home-dir | path join ".cache" "paru")
        ^rm -rf $paru_cache
    }
    if (has yarn) {
        ^yarn cache clean
    }
    if (has conda) {
        ^conda clean -a
    }
    if (has pip) {
        ^pip cache remove "*"
    }
}

def --wrapped mamba-install [...args: string] {
    if $nu.os-info.name == "windows" {
        error make {msg: "mamba-install requires a Unix shell."}
    }
    ^curl -L micro.mamba.pm/install.sh | ^bash ...$args
}

if not ("MAMBA_ROOT_PREFIX" in $env) {
    $env.MAMBA_ROOT_PREFIX = ($nu.home-dir | path join ".conda")
}

def --env mamba-init [] {
    if not (has micromamba) {
        error make {msg: "Failed to initialize mamba: micromamba not found."}
    }
    $env.MAMBA_ROOT_PREFIX = ($nu.home-dir | path join "micromamba")
}

if (has micromamba) {
    try { mamba-init } catch { }
}

def --wrapped mamba [...args: string] {
    if not (has micromamba) {
        error make {msg: "micromamba is not installed."}
    }
    ^micromamba ...$args
}

def --wrapped conda [...args: string] {
    if (has conda) {
        ^conda ...$args
    } else if (has micromamba) {
        ^micromamba ...$args
    } else {
        error make {msg: "Neither conda nor micromamba is installed."}
    }
}

if (has pyenv) {
    let result = (try { ^pyenv root | complete } catch { {exit_code: 1, stdout: ""} })
    if ($result.exit_code == 0) {
        let root = ($result.stdout | str trim)
        if (($root | str length) > 0) {
            __nurc_cmd_prepend_path [($root | path join "shims")]
        }
    }
}

if (__nurc_cmd_is_arch) {
    __nurc_cmd_prepend_path [($nu.home-dir | path join ".local" "share" "JetBrains" "Toolbox" "scripts")]
}

# ---------------------------------------------------------------------------
# Cross-platform helpers corresponding to powershell.ps1
# ---------------------------------------------------------------------------

def pwdd [] {
    let pwd = ($env.PWD | into string)
    let home = ($nu.home-dir | into string)
    if $nu.os-info.name == "windows" {
        let p_low = ($pwd | str lowercase)
        let h_low = ($home | str lowercase)
        if $p_low == $h_low {
            "~"
        } else if ($p_low | str starts-with ($h_low + "\\")) {
            ("~" + ($pwd | str substring ($home | str length)..))
        } else {
            $pwd
        }
    } else if $pwd == $home {
        "~"
    } else if ($pwd | str starts-with ($home + "/")) {
        ("~" + ($pwd | str substring ($home | str length)..))
    } else {
        $pwd
    }
}

def ln-s [target: string, link: string] {
    if $nu.os-info.name == "windows" {
        let shell = if (has pwsh) {
            __nurc_cmd_ext_path "pwsh"
        } else if (has powershell) {
            __nurc_cmd_ext_path "powershell"
        } else if (has powershell.exe) {
            __nurc_cmd_ext_path "powershell.exe"
        } else {
            ""
        }
        if ($shell | is-empty) {
            error make {msg: "PowerShell is required to create symbolic links on Windows."}
        }
        with-env { NURC_LN_TARGET: $target, NURC_LN_LINK: $link } {
            let cmd = [$shell "-NoProfile" "-NonInteractive" "-Command" '$ErrorActionPreference = "Stop"; New-Item -ItemType SymbolicLink -Path $env:NURC_LN_LINK -Target $env:NURC_LN_TARGET | Out-Null']
            run-external ...$cmd
        }
    } else {
        if not (has ln) {
            error make {msg: "ln is required to create symbolic links."}
        }
        ^ln -s -- $target $link
    }
}

def --wrapped su [...args: string] {
    if $nu.os-info.name != "windows" {
        ^su ...$args
        return
    }
    let shell = if (has pwsh) {
        __nurc_cmd_ext_path "pwsh"
    } else if (has powershell) {
        __nurc_cmd_ext_path "powershell"
    } else if (has powershell.exe) {
        __nurc_cmd_ext_path "powershell.exe"
    } else {
        ""
    }
    if ($shell | is-empty) {
        error make {msg: "PowerShell is required to elevate."}
    }
    with-env { NURC_SU_SHELL: $shell } {
        let cmd = [$shell "-NoProfile" "-Command" 'Start-Process -FilePath $env:NURC_SU_SHELL -Verb RunAs']
        run-external ...$cmd
    }
}

def cropv [file: string, length: int] {
    let x = (((2560 - $length) / 2) | math floor | into int)
    let filter = $"crop=($length):1440:($x):0"
    ^ffmpeg -hide_banner -i $file -filter:v $filter out.mp4
}

def mp3v0 [file: string] {
    let parsed = ($file | path parse)
    let out = ($parsed.stem + ".mp3")
    ^ffmpeg -hide_banner -i $file -c:a libmp3lame -q:a 0 $out
}
