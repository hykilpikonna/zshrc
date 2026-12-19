# Session helpers: proxy, SSH, tmux attachment, subtitle, and file upload.

$env.NURC_PROXY = ($env.NURC_PROXY? | default "")

def --env setproxy [addr?: string, port?: string] {
    let host = if ($addr == null) {
        "127.0.0.1"
    } else if (($addr | str length) == 0) {
        "127.0.0.1"
    } else {
        $addr
    }
    let port_text = if ($port == null) {
        "7890"
    } else if (($port | str length) == 0) {
        "7890"
    } else {
        $port
    }
    let full = $"($host):($port_text)"
    let proxy = $"http://($full)"
    $env.https_proxy = $proxy
    $env.http_proxy = $proxy
    $env.all_proxy = $proxy
    $env.HTTPS_PROXY = $proxy
    $env.HTTP_PROXY = $proxy
    $env.ALL_PROXY = $proxy
    $env.NURC_PROXY = $full
    if $nu.is-interactive {
        print $"(ansi green)Using proxy! ($full)(ansi reset)"
    } else {
        print $"Using proxy! ($full)"
    }
}

def --wrapped ssh [...args: string] {
    if (($env.TERM? | default "") == "xterm-kitty") {
        with-env { TERM: "xterm-256color" } {
            ^ssh ...$args
        }
    } else {
        ^ssh ...$args
    }
}

def subtitle [file?: string] {
    let path = if ($file == null) { "" } else { $file | into string }
    if (($path | str length) == 0) {
        error make { msg: "Usage: subtitle <file>" }
    }
    with-env { CUDA_VISIBLE_DEVICES: "1" } {
        ^auto_subtitle --srt_only True --model large $path
    }
}

def upload [file?: string] {
    let path = if ($file == null) { "" } else { $file | into string }
    if (($path | str length) == 0) {
        error make { msg: "Usage: upload <file>" }
    }
    let password = ($env.UP_PASSWORD? | default "")
    if (($password | str length) == 0) {
        error make { msg: "Error: Password not set, please export UP_PASSWORD=xxx" }
    }
    if not ($path | path exists) {
        error make { msg: "Error: File not found." }
    }
    let kind = (try { $path | path type } catch { "" })
    let is_dir = if $kind == "dir" {
        true
    } else if $kind == "symlink" {
        try { (($path | path expand | path type) == "dir") } catch { false }
    } else {
        false
    }
    if $is_dir {
        error make { msg: "Error: File not found." }
    }

    let credential = $"azalea:($password)"
    let form = $"path=@($path)"
    let server = "https://daisy.hydev.org/upload?path=/"
    if (has "curl.exe") {
        ^curl.exe -u $credential -F $form $server
    } else if (has "curl") {
        ^curl -u $credential -F $form $server
    } else {
        error make { msg: "curl is required for upload." }
    }
}

def __nurc_session_is_wsl [] {
    if ((($env.WSL_DISTRO_NAME? | default "") | str length) > 0) {
        return true
    }
    if ((($env.WSL_INTEROP? | default "") | str length) > 0) {
        return true
    }
    if $nu.os-info.name != "linux" {
        return false
    }
    for probe in ["/proc/sys/kernel/osrelease" "/proc/version"] {
        if ($probe | path exists) {
            let content = (try { open --raw $probe } catch { "" })
            let lower = ($content | str lowercase)
            if (($lower | str contains "microsoft") or ($lower | str contains "wsl")) {
                return true
            }
        }
    }
    false
}

def __nurc_session_is_socket [path: string] {
    if (($path | str length) == 0) {
        return false
    }
    if not ($path | path exists) {
        return false
    }
    try {
        let kind = ($path | path type)
        if $kind == "socket" {
            return true
        }
        if $kind == "symlink" {
            let target = ($path | path expand)
            return (($target | path type) == "socket")
        }
        false
    } catch {
        false
    }
}

def --env __nurc_session_init_ssh_agent [] {
    if (($env.NURC_SESSION_DISABLED? | default "") == "1") {
        return
    }
    if $nu.os-info.family != "unix" {
        return
    }

    let home = ($nu.home-dir | into string)
    let ssh_dir = ($home | path join ".ssh")
    let current = ($ssh_dir | path join "current_agent.sock")

    let scr = ($env.SCR? | default "")
    if (__nurc_session_is_wsl) and (($scr | str length) > 0) {
        let script = ($scr | path join "bin" "wsl-ssh-agent")
        if ($script | path exists) {
            let result = (try {
                do { ^$script } | complete
            } catch {
                { stdout: "", stderr: "", exit_code: 1 }
            })
            let found = ($result.stdout | lines | where {|line| (($line | str trim) | str length) > 0 })
            if ($result.exit_code == 0) and ($found | is-not-empty) {
                $env.SSH_AUTH_SOCK = ($found | first)
                return
            }
        }
    }

    let ssh_tty = ($env.SSH_TTY? | default "")
    let ssh_connection = ($env.SSH_CONNECTION? | default "")
    if (($ssh_tty | str length) == 0) and (($ssh_connection | str length) == 0) {
        return
    }

    let sock = ($env.SSH_AUTH_SOCK? | default "")
    if (($sock | str length) > 0) and ($sock != $current) and (__nurc_session_is_socket $sock) {
        if not ($ssh_dir | path exists) {
            try { mkdir $ssh_dir } catch { }
        }
        try { rm -f $current } catch { }
        try { ^ln -sf $sock $current } catch { }
    }
    if (__nurc_session_is_socket $current) {
        $env.SSH_AUTH_SOCK = $current
    }
}

def __nurc_session_ssh_client_from_multiplexer [] {
    let term = ($env.TERM? | default "")
    ($term =~ '^(tmux|screen)([-.]|$)')
}

def __nurc_session_auto_tmux [] {
    if (($env.NURC_SESSION_DISABLED? | default "") == "1") {
        return
    }
    if not $nu.is-interactive {
        return
    }
    if $nu.os-info.family != "unix" {
        return
    }
    if ((($env.TMUX? | default "") | str length) > 0) {
        return
    }
    if ((($env.SSH_TTY? | default "") | str length) == 0) {
        return
    }
    if (__nurc_session_ssh_client_from_multiplexer) {
        return
    }
    if not (has "tmux") {
        return
    }

    let old_session = (do { ^tmux has-session -t "=ssh_tmux" } | complete)
    let new_session = (do { ^tmux has-session -t "=ssh" } | complete)
    if ($old_session.exit_code == 0) and ($new_session.exit_code != 0) {
        try {
            do { ^tmux rename-session -t "=ssh_tmux" ssh } | complete | ignore
        } catch { }
    }
    try {
        ^tmux attach-session -t "=ssh"
    } catch {
        try { ^tmux new-session -s ssh } catch { }
    }
}

try { __nurc_session_init_ssh_agent } catch { }
try { __nurc_session_auto_tmux } catch { }
