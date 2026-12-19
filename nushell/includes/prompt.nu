# Prompt, title, PR detection, and prompt-color helpers.
# Sourced by nushell/rc.nu; mirrors fish/includes/prompt.fish.

def __nurc_prompt_has_external [name: string] {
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

def __nurc_prompt_capture [cmd: string, args: list<string>] {
    try {
        let result = (^$cmd ...$args | complete)
        {
            stdout: ($result.stdout | into string)
            stderr: ($result.stderr | into string)
            exit_code: ($result.exit_code | into int)
        }
    } catch {
        { stdout: "", stderr: "", exit_code: 127 }
    }
}

def __nurc_prompt_git [args: list<string>] {
    if not (__nurc_prompt_has_external "git") {
        return null
    }
    let result = (__nurc_prompt_capture "git" $args)
    if $result.exit_code != 0 {
        return null
    }
    $result
}

def __nurc_prompt_gh [args: list<string>] {
    if not (__nurc_prompt_has_external "gh") {
        return { stdout: "", stderr: "", exit_code: 127 }
    }

    let parent = (try { job id | into int } catch { 0 })
    let tag = (try { random int 1..1000000000 } catch { 424242 })
    let worker = (try {
        job spawn --auto-kill {
            let result = (try {
                with-env { GH_PROMPT_DISABLED: "1", GIT_TERMINAL_PROMPT: "0", GH_PAGER: "cat", PAGER: "cat" } {
                    ^gh ...$args | complete
                }
            } catch {
                { stdout: "", stderr: "", exit_code: 127 }
            })
            {
                stdout: (($result.stdout? | default "") | into string)
                stderr: (($result.stderr? | default "") | into string)
                exit_code: (($result.exit_code? | default 127) | into int)
            } | job send $parent --tag $tag
        }
    } catch {
        null
    })
    if $worker == null {
        return { stdout: "", stderr: "", exit_code: 124 }
    }

    let message = (try {
        job recv --tag $tag --timeout 1sec
    } catch {
        null
    })
    try { job kill $worker } catch {}
    try { job flush --tag $tag } catch {}
    if $message == null {
        return { stdout: "", stderr: "", exit_code: 124 }
    }

    let stdout = (try { $message | get stdout | into string } catch { "" })
    let stderr = (try { $message | get stderr | into string } catch { "" })
    let exit_code = (try { $message | get exit_code | into int } catch { 1 })
    { stdout: $stdout, stderr: $stderr, exit_code: $exit_code }
}

def __nurc_prompt_color [color: string] {
    let value = (($color | default "") | into string | str trim)
    if ($value | is-empty) {
        return "\u{1b}[m"
    }
    let lower = ($value | str lowercase)
    if $lower == "normal" { return "\u{1b}[m" }
    if $lower == "blue" { return "\u{1b}[34m" }
    if $lower == "yellow" { return "\u{1b}[33m" }
    if $lower == "magenta" { return "\u{1b}[35m" }
    if $lower == "purple" { return "\u{1b}[35m" }
    if $lower == "green" { return "\u{1b}[32m" }
    if $lower == "brgreen" { return "\u{1b}[92m" }
    if $lower == "cyan" { return "\u{1b}[36m" }
    if $lower == "red" { return "\u{1b}[31m" }
    if $lower == "white" { return "\u{1b}[97m" }
    if $lower == "black" { return "\u{1b}[30m" }
    let hex = ($value | str replace --regex "^#" "")
    if ($hex =~ "^[0-9A-Fa-f]{6}$") {
        let r = ($hex | str substring 0..<2 | into int --radix 16)
        let g = ($hex | str substring 2..<4 | into int --radix 16)
        let b = ($hex | str substring 4..<6 | into int --radix 16)
        return $"\u{1b}[38;2;($r);($g);($b)m"
    }
    "\u{1b}[m"
}

def __nurc_prompt_short_component [name: string] {
    let chars = ($name | split chars)
    if (($chars | length) <= 1) {
        $name
    } else if ($name | str starts-with ".") {
        ($chars | first 2 | str join)
    } else {
        ($chars | first 1 | str join)
    }
}

def __nurc_prompt_is_path_prefix [part: string] {
    let sep = (char path_sep)
    (($part == $sep) or ($part | str ends-with $sep) or ($part | str ends-with ":") or ($part | str starts-with (char back_slash)))
}

def __nurc_prompt_path [] {
    let raw = ((($env | get -o PWD | default "") | into string))
    let clean = ($raw | str replace --all --regex "[[:cntrl:]]" "")
    if ($clean | is-empty) {
        return ""
    }
    let home = ((($nu.home-dir? | default "") | into string))
    if ($home | is-not-empty) {
        let rel = (try { $clean | path relative-to $home } catch { null })
        if $rel != null {
            if ($rel | is-empty) {
                return "~"
            }
            let parts = ($rel | path split)
            let count = ($parts | length)
            let shortened = ($parts | enumerate | each {|item|
                if ($item.index == ($count - 1)) {
                    $item.item
                } else {
                    __nurc_prompt_short_component $item.item
                }
            })
            return ((("~" | append $shortened) | path join))
        }
    }
    let parts = ($clean | path split)
    let count = ($parts | length)
    if $count == 0 {
        return $clean
    }
    let shortened = ($parts | enumerate | each {|item|
        if ($item.index == ($count - 1)) {
            $item.item
        } else if (($item.index == 0) and (__nurc_prompt_is_path_prefix $item.item)) {
            $item.item
        } else {
            __nurc_prompt_short_component $item.item
        }
    })
    ($shortened | path join)
}

def __nurc_prompt_hostname_raw [] {
    mut raw = ""
    try {
        let host = (sys host)
        let value = ($host.hostname | into string | str trim)
        if ($value | is-not-empty) {
            $raw = $value
        }
    } catch {
    }
    if ($raw | is-empty) {
        $raw = ((($env | get -o COMPUTERNAME | default "") | into string))
    }
    if ($raw | is-empty) {
        $raw = ((($env | get -o HOSTNAME | default "") | into string))
    }
    let short = ($raw | split row "." | first | default "")
    ($short | str replace --all --regex "[[:cntrl:]]" "")
}

def __nurc_prompt_username [] {
    let user = ((($env | get -o USER | default "") | into string))
    if ($user | is-not-empty) {
        return ($user | str replace --all --regex "[[:cntrl:]]" "")
    }
    let username = ((($env | get -o USERNAME | default "") | into string))
    ($username | str replace --all --regex "[[:cntrl:]]" "")
}

def __nurc_prompt_update_notification [] {
    let root = ((($env | get -o ZSHRC_ROOT | default "") | into string))
    let base = ((($env | get -o BASEDIR | default "") | into string))
    let chosen = if ($root | is-not-empty) { $root } else { $base }
    if ($chosen | is-empty) {
        return ""
    }
    let file = ($chosen | path join ".git" "zshrc-update-notification")
    if not ($file | path exists) {
        return ""
    }
    let message = (try { open --raw $file | str trim } catch { "" })
    try { rm -f $file } catch {}
    if ($message | is-empty) {
        return ""
    }
    let gray = (__nurc_prompt_color "777777")
    let cyan = (__nurc_prompt_color "55CDFC")
    let green = (__nurc_prompt_color "green")
    let reset = (__nurc_prompt_color "normal")
    $"($gray)[($cyan)zshrc($gray)] ($green)($message)\n($reset)"
}

def __nurc_prompt_pr_cache_file [] {
    let cache_dir = ((($nu.cache-dir? | default ($nu.temp-dir? | default "")) | into string))
    if ($cache_dir | is-empty) {
        return ""
    }
    ($cache_dir | path join "zshrc-nu-prompt-pr.json")
}

def __nurc_prompt_pr_cache_read [key: string, now: int] {
    let file = (__nurc_prompt_pr_cache_file)
    if ($file | is-empty) or not ($file | path exists) {
        return null
    }
    let data = (try { open --raw $file | from json } catch { null })
    if $data == null {
        return null
    }
    if not ((($data | describe) | str starts-with "record")) {
        return null
    }
    if ((($data | get -o key | default "") | into string) != $key) {
        return null
    }
    let when = (try { $data | get -o time | into int } catch { null })
    if $when == null {
        return null
    }
    let age = ($now - $when)
    if ($age < 0) or ($age >= 300) {
        return null
    }
    let number = ((($data | get -o number | default "__none") | into string))
    let color = ((($data | get -o color | default "green") | into string))
    {
        number: $number
        color: (if ($color | is-empty) { "green" } else { $color })
    }
}

def __nurc_prompt_pr_cache_write [key: string, now: int, number: string, color: string] {
    let file = (__nurc_prompt_pr_cache_file)
    if ($file | is-empty) {
        return
    }
    try {
        let dir = ($file | path dirname)
        if not ($dir | path exists) {
            mkdir $dir
        }
        { key: $key, time: $now, number: $number, color: $color } | to json | save --force $file
    } catch {
    }
}

def __nurc_prompt_github_owner_from_url [url: string] {
    let value = ($url | str trim)
    if ($value | is-empty) {
        return ""
    }
    let https = ($value | parse --regex "^https?://[^/]+/(?<owner>[^/]+)/.*$")
    if ($https | is-not-empty) {
        return ($https | first | get owner)
    }
    let ssh = ($value | parse --regex "^ssh://[^@]+@[^/]+/(?<owner>[^/]+)/.*$")
    if ($ssh | is-not-empty) {
        return ($ssh | first | get owner)
    }
    let scp = ($value | parse --regex "^[^@]+@[^:]+:(?<owner>[^/]+)/.*$")
    if ($scp | is-not-empty) {
        return ($scp | first | get owner)
    }
    ""
}

def __nurc_prompt_remote_url [remote: string] {
    if ($remote | is-empty) {
        return ""
    }
    if (($remote =~ "://") or ($remote =~ "^[^@]+@[^:]+:")) {
        return $remote
    }
    let result = (__nurc_prompt_git ["remote", "get-url", $remote])
    if $result == null {
        return ""
    }
    (($result.stdout | lines | first | default "") | str trim)
}

def __nurc_prompt_pr_by_head [head_owner: string, head_branch: string] {
    if ($head_owner | is-empty) or ($head_branch | is-empty) {
        return null
    }
    let jq = 'map(select(.state == "OPEN" or .state == "MERGED")) | sort_by(.updatedAt) | reverse | .[] | [.number, .state, .headRepositoryOwner.login, .headRefName] | @tsv'
    let result = (__nurc_prompt_gh [
        "pr", "list", "--head", $head_branch, "--state", "all", "--limit", "50",
        "--json", "number,state,updatedAt,headRefName,headRepositoryOwner",
        "--jq", $jq
    ])
    if $result.exit_code != 0 {
        return null
    }
    let tab = (char tab)
    for line in ($result.stdout | lines) {
        let row = ($line | str replace --all (char carriage_return) "")
        if ($row | is-empty) {
            continue
        }
        let fields = ($row | split row $tab)
        if ($fields | length) < 4 {
            continue
        }
        let owner = ($fields | get 2)
        let branch = ($fields | get 3)
        if ($owner == $head_owner) and ($branch == $head_branch) {
            return {
                number: ($fields | get 0)
                state: ($fields | get 1)
            }
        }
    }
    null
}

def __nurc_prompt_repo_key [] {
    let git_root = (__nurc_prompt_git ["rev-parse", "--show-toplevel"])
    if $git_root != null {
        let path = (($git_root.stdout | lines | first | default "") | str trim)
        if ($path | is-not-empty) {
            return $path
        }
    }
    if (__nurc_prompt_has_external "jj") {
        let result = (__nurc_prompt_capture "jj" ["root", "--ignore-working-copy"])
        if $result.exit_code == 0 {
            let path = (($result.stdout | lines | first | default "") | str trim)
            if ($path | is-not-empty) {
                return $path
            }
        }
    }
    ""
}

def __nurc_prompt_pr_state [branch: string] {
    if ($branch | is-empty) {
        return null
    }
    if not (__nurc_prompt_has_external "gh") {
        return null
    }

    let repo_key = (__nurc_prompt_repo_key)
    let cache_key = $"($repo_key):($branch):pr-v2"
    let now = (date now | format date "%s" | into int)
    let cached = (__nurc_prompt_pr_cache_read $cache_key $now)
    if $cached != null {
        if $cached.number == "__none" {
            return null
        }
        let color = if ($cached.color | is-empty) { "green" } else { $cached.color }
        return { number: $cached.number, color: $color }
    }

    let owner_result = (__nurc_prompt_gh ["repo", "view", "--json", "owner", "--jq", ".owner.login"])
    if $owner_result.exit_code != 0 {
        return null
    }
    let repo_owner = (($owner_result.stdout | lines | first | default "") | str trim)
    if ($repo_owner | is-empty) {
        return null
    }

    mut pr = (__nurc_prompt_pr_by_head $repo_owner $branch)
    if $pr == null {
        let remote_result = (__nurc_prompt_git ["config", "--get", $"branch.($branch).remote"])
        let merge_result = (__nurc_prompt_git ["config", "--get", $"branch.($branch).merge"])
        let branch_remote = if $remote_result == null { "" } else { (($remote_result.stdout | lines | first | default "") | str trim) }
        let branch_merge = if $merge_result == null { "" } else { (($merge_result.stdout | lines | first | default "") | str trim) }
        if ($branch_remote | is-not-empty) and ($branch_merge | is-not-empty) {
            let branch_head = ($branch_merge | str replace --regex "^refs/heads/" "")
            if $branch_head != $branch_merge {
                let remote_url = (__nurc_prompt_remote_url $branch_remote)
                let remote_owner = (__nurc_prompt_github_owner_from_url $remote_url)
                if ($remote_owner | is-not-empty) and ($"($remote_owner):($branch_head)" != $"($repo_owner):($branch)") {
                    $pr = (__nurc_prompt_pr_by_head $remote_owner $branch_head)
                }
            }
        }
    }

    let pr_number = if $pr == null { "" } else { (($pr.number | into string) | str trim) }
    let pr_state = if $pr == null { "" } else { (($pr.state | into string) | str trim) }
    let pr_color = if $pr_state == "MERGED" { "purple" } else { "green" }

    if not ($pr_number =~ "^[0-9]+$") {
        __nurc_prompt_pr_cache_write $cache_key $now "__none" ""
        return null
    }
    __nurc_prompt_pr_cache_write $cache_key $now $pr_number $pr_color
    { number: $pr_number, color: $pr_color }
}

def __nurc_prompt_git_unpushed_count [] {
    let upstream_result = (__nurc_prompt_git ["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"])
    if $upstream_result == null {
        return null
    }
    let upstream = (($upstream_result.stdout | lines | first | default "") | str trim)
    if ($upstream | is-empty) {
        return null
    }
    let count_result = (__nurc_prompt_git ["rev-list", "--count", $"($upstream)..HEAD"])
    if $count_result == null {
        return null
    }
    let count = (($count_result.stdout | str trim))
    if ($count =~ "^[0-9]+$") {
        $count
    } else {
        null
    }
}

def __nurc_prompt_git_state [] {
    if not (__nurc_prompt_has_external "git") {
        return null
    }
    let inside = (__nurc_prompt_capture "git" ["rev-parse", "--is-inside-work-tree"])
    let is_tree = (($inside.stdout | lines | first | default "") | str trim)
    if ($inside.exit_code != 0) or ($is_tree != "true") {
        return null
    }

    let symbolic = (__nurc_prompt_git ["symbolic-ref", "--quiet", "--short", "HEAD"])
    let branch_raw = if $symbolic == null { "" } else { (($symbolic.stdout | lines | first | default "") | str trim) }
    let pr_branch = $branch_raw
    mut branch = $branch_raw
    if ($branch | is-empty) {
        let short = (__nurc_prompt_git ["rev-parse", "--short", "HEAD"])
        if $short != null {
            $branch = (($short.stdout | lines | first | default "") | str trim)
        }
    }
    if ($branch | is-empty) {
        return null
    }

    let status_result = (__nurc_prompt_git ["status", "--porcelain=v1", "--branch"])
    if $status_result == null {
        return null
    }
    let lines = ($status_result.stdout | lines)
    let header = ($lines | first | default "")
    mut flags = []
    mut changed = false

    let behind = if ($header | str contains "behind ") {
        let matches = ($header | parse --regex "behind (?<n>[0-9]+)")
        if ($matches | is-not-empty) {
            $"v($matches | first | get n)"
        } else {
            ""
        }
    } else {
        ""
    }

    let ahead = (__nurc_prompt_git_unpushed_count)
    if $ahead != null {
        let ahead_int = ($ahead | into int)
        if $ahead_int > 0 {
            $flags = ($flags | append $"^($ahead)")
            $changed = true
        }
    }
    if ($behind | is-not-empty) {
        $flags = ($flags | append $behind)
    }

    for line in ($lines | skip 1 | where {|row| ($row | is-not-empty) }) {
        $changed = true
        let index_char = if (($line | str length) >= 1) { $line | str substring 0..<1 } else { " " }
        let worktree_char = if (($line | str length) >= 2) { $line | str substring 1..<2 } else { " " }

        if ($line =~ "^(UU|AA|DD|AU|UA|DU|UD)") {
            if not ("x" in $flags) {
                $flags = ($flags | append "x")
            }
            continue
        }
        if ($line | str starts-with "??") {
            if not ("?" in $flags) {
                $flags = ($flags | append "?")
            }
            continue
        }
        if $index_char != " " {
            if not ("+" in $flags) {
                $flags = ($flags | append "+")
            }
        }
        if $worktree_char != " " {
            if not ("!" in $flags) {
                $flags = ($flags | append "!")
            }
        }
    }

    let segment = if ($flags | is-empty) {
        $"git:($branch)"
    } else {
        $"git:($branch) ($flags | str join "")"
    }
    let color = if $changed { "yellow" } else { "777777" }
    let pr = (__nurc_prompt_pr_state $pr_branch)
    { segment: $segment, color: $color, pr: $pr }
}

def __nurc_prompt_jj_state [] {
    if not (__nurc_prompt_has_external "jj") {
        return null
    }
    let root = (__nurc_prompt_capture "jj" ["root", "--ignore-working-copy"])
    if $root.exit_code != 0 {
        return null
    }

    let info_result = (__nurc_prompt_capture "jj" [
        "log", "--no-graph", "--ignore-working-copy", "--color=never", "-r", "@",
        "--template", 'separate(" ", change_id.shortest(8), bookmarks.join("|"), if(conflict, "x")) ++ "\n"'
    ])
    if $info_result.exit_code != 0 {
        return null
    }
    let info = ($info_result.stdout | lines | first | default "")
    if ($info | is-empty) {
        return null
    }

    let diff_result = (__nurc_prompt_capture "jj" ["diff", "--summary", "--ignore-working-copy"])
    let diff_summary = if $diff_result.exit_code == 0 { ($diff_result.stdout | str trim) } else { "" }
    let color = if ($diff_summary | is-not-empty) { "yellow" } else { "777777" }

    let bookmarks_result = (__nurc_prompt_capture "jj" [
        "log", "--no-graph", "--ignore-working-copy", "--color=never", "-r", "bookmarks() & @",
        "--template", 'bookmarks.join("\n") ++ "\n"'
    ])
    let pr_branch = if $bookmarks_result.exit_code == 0 {
        let first = ($bookmarks_result.stdout | lines | first | default "")
        ($first | str replace --regex '\*$' "")
    } else {
        ""
    }
    let pr = (__nurc_prompt_pr_state $pr_branch)
    { segment: $"jj:($info)", color: $color, pr: $pr }
}

def __nurc_prompt_vcs_state [] {
    let jj_state = (__nurc_prompt_jj_state)
    if $jj_state != null {
        return $jj_state
    }
    let git_state = (__nurc_prompt_git_state)
    if $git_state != null {
        return $git_state
    }
    { segment: "", color: "777777", pr: null }
}

def nurc-title [command?: string] {
    let raw_host = (__nurc_prompt_hostname_raw)
    let ssh_tty = ($env | get -o SSH_TTY)
    let tmux = ($env | get -o TMUX)
    let ssh = if ($ssh_tty != null) and ($tmux == null) {
        let host = if (($raw_host | str length) > 10) {
            $raw_host | str substring 0..<10
        } else {
            $raw_host
        }
        "[" + $host + "]"
    } else {
        ""
    }

    let cmd = if ($command == null) {
        ""
    } else {
        (($command | into string) | str replace --all --regex "[[:cntrl:]]" "")
    }
    let cmd_short = if (($cmd | str length) > 20) {
        $cmd | str substring 0..<20
    } else {
        $cmd
    }
    let path = (__nurc_prompt_path)
    let parts = ([$ssh $cmd_short $path] | where {|part| ($part | is-not-empty) })
    ($parts | str join " ")
}

def nurc-prompt [] {
    let notif = (__nurc_prompt_update_notification)
    let raw_host = (__nurc_prompt_hostname_raw)
    let host = ($raw_host | str replace --regex "^HyDEV-" "")
    let now = (date now)

    let c55 = (__nurc_prompt_color "55CDFC")
    let cpink = (__nurc_prompt_color "F7A8B8")
    let cwhite = (__nurc_prompt_color "FFFFFF")
    let cblue = (__nurc_prompt_color "blue")
    let cyellow = (__nurc_prompt_color "yellow")
    let cgreen = (__nurc_prompt_color "brgreen")
    let cnormal = (__nurc_prompt_color "normal")

    let date_segment = if $host == "HyDEV" {
        (__nurc_prompt_color "magenta") + ($now | format date "%a %m-%d %H:%M") + " "
    } else {
        $c55 + ($now | format date "%a") + " " + $cpink + ($now | format date "%m-") + $cwhite + ($now | format date "%d") + " " + $cpink + ($now | format date "%H:") + $c55 + ($now | format date "%M") + " "
    }

    let host_segment = if $host == "HyDEV" {
        $c55 + "H" + $cpink + "y" + $cwhite + "D" + $cpink + "E" + $c55 + "V "
    } else {
        $cblue + $host + " "
    }

    let git_user = ((($env | get -o GIT_USER | default "") | into string))
    let git_email = ((($env | get -o GIT_EMAIL | default "") | into string))
    let id_segment = if ($git_user | is-not-empty) or ($git_email | is-not-empty) {
        $"Git ID: ($git_user) | ($git_email) "
    } else {
        let user = (__nurc_prompt_username)
        $"($user) "
    }

    let proxy = ((($env | get -o NURC_PROXY | default "") | into string))
    let proxy_text = if ($proxy | is-not-empty) {
        $"proxy ($proxy) "
    } else {
        ""
    }

    let path = (__nurc_prompt_path)
    let vcs = (__nurc_prompt_vcs_state)
    let vcs_text = if ($vcs.segment | is-empty) {
        ""
    } else {
        let base_color = (__nurc_prompt_color $vcs.color)
        let pr = $vcs.pr
        let pr_part = if ($pr != null) {
            let number = (($pr | get -o number | default "") | into string)
            if ($number | is-empty) {
                ""
            } else {
                let pr_color = (__nurc_prompt_color (($pr | get -o color | default "green") | into string))
                " " + $pr_color + "#" + $number + $base_color
            }
        } else {
            ""
        }
        " " + $base_color + "[" + $vcs.segment + $pr_part + "]" + $cnormal
    }

    let notification_line = if ($notif | is-empty) { "" } else { $notif }
    "\n" + $notification_line + $date_segment + $host_segment + $cyellow + $id_segment + $cgreen + $proxy_text + $cnormal + $path + $vcs_text + "\n"
}

def __nurc_prompt_rgb_from_code [code: string, foreground: bool] {
    let raw = ($code | str trim)
    if ($raw | is-empty) {
        return null
    }
    if ($raw | str starts-with "#") {
        let hex = ($raw | str replace --regex "^#" "")
        if not ($hex =~ "^[0-9A-Fa-f]{6}$") {
            return null
        }
        let r = ($hex | str substring 0..<2 | into int --radix 16)
        let g = ($hex | str substring 2..<4 | into int --radix 16)
        let b = ($hex | str substring 4..<6 | into int --radix 16)
        let kind = if $foreground { "38" } else { "48" }
        return $"\u{1b}[($kind);2;($r);($g);($b)m"
    }
    let normalized = ($raw | str replace --all "," " " | str replace --all ";" " " | str trim)
    let parts = ($normalized | split row " " | where {|part| ($part | is-not-empty) })
    if ($parts | length) != 3 {
        return null
    }
    for part in $parts {
        if not ($part =~ "^[0-9]+$") {
            return null
        }
        let value = ($part | into int)
        if ($value < 0) or ($value > 255) {
            return null
        }
    }
    let r = ($parts | get 0 | into int)
    let g = ($parts | get 1 | into int)
    let b = ($parts | get 2 | into int)
    let kind = if $foreground { "38" } else { "48" }
    $"\u{1b}[($kind);2;($r);($g);($b)m"
}

def __nurc_prompt_colorize [text: string] {
    mut out = ($text | into string)
    let codes = [
        { code: "&0", ansi: "\u{1b}[0;30m" }
        { code: "&1", ansi: "\u{1b}[0;34m" }
        { code: "&2", ansi: "\u{1b}[0;32m" }
        { code: "&3", ansi: "\u{1b}[0;36m" }
        { code: "&4", ansi: "\u{1b}[0;31m" }
        { code: "&5", ansi: "\u{1b}[0;35m" }
        { code: "&6", ansi: "\u{1b}[0;33m" }
        { code: "&7", ansi: "\u{1b}[0;37m" }
        { code: "&8", ansi: "\u{1b}[1;30m" }
        { code: "&9", ansi: "\u{1b}[1;34m" }
        { code: "&a", ansi: "\u{1b}[1;32m" }
        { code: "&b", ansi: "\u{1b}[1;36m" }
        { code: "&c", ansi: "\u{1b}[1;31m" }
        { code: "&d", ansi: "\u{1b}[1;35m" }
        { code: "&e", ansi: "\u{1b}[1;33m" }
        { code: "&f", ansi: "\u{1b}[1;37m" }
        { code: "&r", ansi: "\u{1b}[0m" }
        { code: "&n", ansi: "\n" }
    ]
    for item in $codes {
        $out = ($out | str replace --all $item.code $item.ansi)
    }

    loop {
        let fg_at = ($out | str index-of "&gf(")
        let bg_at = ($out | str index-of "&gb(")
        let start = if $fg_at < 0 {
            $bg_at
        } else if $bg_at < 0 {
            $fg_at
        } else if $fg_at < $bg_at {
            $fg_at
        } else {
            $bg_at
        }
        if $start < 0 {
            break
        }
        let close = ($out | str index-of ")" --range (($start + 4)..))
        if $close < 0 {
            break
        }
        let is_fg = (($out | str substring ($start)..<($start + 4)) == "&gf(")
        let code = ($out | str substring ($start + 4)..<($close))
        let ansi = (__nurc_prompt_rgb_from_code $code $is_fg)
        if $ansi == null {
            break
        }
        let before = ($out | str substring 0..<($start))
        let after = if (($close + 1) >= ($out | str length)) {
            ""
        } else {
            $out | str substring ($close + 1)..
        }
        $out = ($before + $ansi + $after)
    }
    $out
}

def pcolor [...text: string] {
    let joined = ($text | str join " ")
    print (__nurc_prompt_colorize $joined)
}

def --env prompt-reset [] {
    $env.NURC_PROXY = ""
    try { rm -f (__nurc_prompt_pr_cache_file) } catch {}
}

$env.PROMPT_COMMAND = {|| nurc-prompt }
$env.PROMPT_COMMAND_RIGHT = {|| "" }
$env.PROMPT_INDICATOR = "\u{1b}[m> "
$env.PROMPT_INDICATOR_VI_NORMAL = "\u{1b}[m> "
$env.PROMPT_INDICATOR_VI_INSERT = "\u{1b}[m> "

if $nu.is-interactive {
    $env.config.shell_integration.osc2 = false
    if ((($env | get -o __NURC_PROMPT_TITLE_HOOK | default "") | into string) != "1") {
        let config = ($env.config? | default {})
        let hooks = ($config | get -o hooks | default {})
        let existing = ($hooks | get -o pre_prompt | default [])
        let existing_exec = ($hooks | get -o pre_execution | default [])
        let title_hook = {||
            let title = ((nurc-title) | str replace --all --regex "[[:cntrl:]]" "")
            print -n $"\u{1b}]2;($title)\u{7}"
        }
        let title_command_hook = {||
            try {
                let line = (commandline | into string | str trim)
                mut command = ""
                for token in ($line | split row --regex "[[:space:]]+" | where {|part| ($part | is-not-empty) }) {
                    if ($token =~ "^[A-Za-z_][A-Za-z0-9_]*=") {
                        continue
                    }
                    $command = $token
                    break
                }
                if ($command | is-not-empty) {
                    let title = ((nurc-title $command) | str replace --all --regex "[[:cntrl:]]" "")
                    print -n $"\u{1b}]2;($title)\u{7}"
                }
            } catch {
            }
        }
        let new_hooks = ($hooks
            | upsert pre_prompt ($existing | append $title_hook)
            | upsert pre_execution ($existing_exec | append $title_command_hook))
        $env.config = ($config | upsert hooks $new_hooks)
        $env.__NURC_PROMPT_TITLE_HOOK = "1"
    }
}
