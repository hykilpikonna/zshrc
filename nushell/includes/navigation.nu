# Navigation helpers: a cross-platform port of the fish/zsh-z `z` jump list.

def __nurc_z_datafile [] {
    let zshz_data = ($env.ZSHZ_DATA? | default "")
    if (($zshz_data | str length) > 0) {
        return $zshz_data
    }
    let z_data = ($env._Z_DATA? | default "")
    if (($z_data | str length) > 0) {
        return $z_data
    }
    $nu.home-dir | path join ".z"
}

def __nurc_z_should_unescape [path: string] {
    let double_bs = '\\'
    let is_drive = ($path =~ '^[A-Za-z]:[\\/]')
    let is_unc = ($path | str starts-with $double_bs)
    if not ($is_drive or $is_unc) {
        return true
    }
    if $is_unc {
        # Raw UNC paths start with exactly two backslashes; zsh-z escapes
        # both of them (four backslashes).
        if ($path =~ '^\\\\[^\\]') {
            return false
        }
        return true
    }
    # Escaped Windows paths from zsh-z double their backslashes.
    ($path | str contains $double_bs)
}

def __nurc_z_unescape_path [path: string] {
    if not (__nurc_z_should_unescape $path) {
        return $path
    }
    let bs = (char --integer 92)
    let chars = ($path | split chars)
    let len = ($chars | length)
    mut out = ""
    mut i = 0
    while $i < $len {
        let c = ($chars | get $i)
        if $c == $bs {
            if ($i + 1) < $len {
                $out = $out + ($chars | get ($i + 1))
                $i = $i + 2
            } else {
                $i = $i + 1
            }
        } else {
            $out = $out + $c
            $i = $i + 1
        }
    }
    $out
}

def __nurc_z_escape_path [path: string] {
    let bs = (char --integer 92)
    let double_bs = ($bs + $bs)
    let is_win = (($path =~ '^[A-Za-z]:[\\/]') or ($path | str starts-with $double_bs))
    if $is_win {
        return $path
    }
    $path | str replace --all $bs $double_bs
}

def __nurc_z_norm_path [path: string] {
    let expanded = (try { $path | path expand } catch { $path })
    if ($nu.os-info.name == "windows") {
        $expanded | str lowercase
    } else {
        $expanded
    }
}

def __nurc_z_num [value] {
    let floored = (try { $value | math floor } catch { $value })
    if $value == $floored {
        $floored | into int | into string
    } else {
        $value | into string
    }
}

def __nurc_z_read_entries [datafile: string] {
    if not ($datafile | path exists) {
        return []
    }
    let kind = (try { $datafile | path type } catch { "" })
    if $kind == "dir" {
        return []
    }
    let text = (try { open --raw $datafile } catch { "" })
    let cr = (char --integer 13)
    mut entries = []
    for raw_line in ($text | lines) {
        let line = ($raw_line | str trim --right --char $cr)
        let parsed = ($line | parse -r '^(.*)[|]([0-9]+(?:[.][0-9]+)?)[|]([0-9]+)$')
        if not ($parsed | is-empty) {
            let row = ($parsed | first)
            let path = (__nurc_z_unescape_path ($row.capture0 | into string))
            $entries = ($entries | append {
                raw: $line
                path: $path
                rank: ($row.capture1 | into float)
                time: ($row.capture2 | into int)
            })
        }
    }
    $entries
}

def __nurc_z_write_lines [datafile: string, lines: list<string>] {
    let parent = ($datafile | path dirname)
    if (($parent | str length) > 0) and (($parent | path exists) == false) {
        try { mkdir $parent } catch { return false }
    }
    let tmp = $"($datafile).($nu.pid).(random int 0..2147483647)"
    try {
        $lines | save --force $tmp
        mv -f $tmp $datafile | ignore
        true
    } catch {
        try { rm -f $tmp } catch { }
        false
    }
}

def __nurc_z_is_dir [path: string] {
    try {
        (($path | path type) == "dir")
    } catch {
        false
    }
}

def __nurc_z_within [path: string, root: string] {
    try {
        let rel = ($path | path relative-to $root)
        not ($rel | str starts-with "..")
    } catch {
        false
    }
}

def __nurc_z_add [] {
    let pwd = ($env.PWD | into string)
    let home = ($nu.home-dir | into string)
    if $pwd == $home {
        return
    }
    if not (__nurc_z_is_dir $pwd) {
        return
    }

    if (has "zoxide") {
        try {
            do { ^zoxide add $pwd } | complete | ignore
        } catch { }
    }

    let datafile = (__nurc_z_datafile)
    let kind = (try { $datafile | path type } catch { "" })
    if $kind == "dir" {
        return
    }

    let now = (date now | format date "%s" | into int)
    let entries = (__nurc_z_read_entries $datafile)
    mut kept = []
    mut found = false
    mut total = 0.0

    for entry in $entries {
        if not (__nurc_z_is_dir $entry.path) {
            continue
        }
        if $entry.path == $pwd {
            let rank = ($entry.rank + 1)
            $kept = ($kept | append { path: $entry.path, rank: $rank, time: $now })
            $found = true
            $total = $total + $rank
        } else {
            $kept = ($kept | append { path: $entry.path, rank: $entry.rank, time: $entry.time })
            $total = $total + $entry.rank
        }
    }

    if not $found {
        $kept = ($kept | append { path: $pwd, rank: 1.0, time: $now })
        $total = $total + 1
    }

    if ($total | math floor) > 9000 {
        mut aged = []
        for entry in $kept {
            let rank = ($entry.rank * 0.99)
            if ($rank | math floor) >= 1 {
                $aged = ($aged | append { path: $entry.path, rank: $rank, time: $entry.time })
            }
        }
        $kept = $aged
    }

    let lines = ($kept | each {|entry|
        let path = (__nurc_z_escape_path $entry.path)
        let rank = (__nurc_z_num $entry.rank)
        $"($path)|($rank)|($entry.time)"
    })
    __nurc_z_write_lines $datafile $lines | ignore
}

def __nurc_z_remove [datafile: string, target: string] {
    if not ($datafile | path exists) {
        return false
    }
    let entries = (__nurc_z_read_entries $datafile)
    let target_norm = (__nurc_z_norm_path $target)
    let lines = ($entries
        | where {|entry| (__nurc_z_norm_path $entry.path) != $target_norm }
        | each {|entry| $entry.raw })
    let ok = (__nurc_z_write_lines $datafile $lines)
    $ok
}

def --env --wrapped z [...args: string] {
    mut list = false
    mut echo_only = false
    mut remove = false
    mut current_only = false
    mut method = "frecency"
    mut terms = []
    mut end_options = false

    for arg in $args {
        if ($end_options == false) and ($arg == "--") {
            $end_options = true
            continue
        }
        if $end_options == false {
            if $arg == "-l" or $arg == "--list" {
                $list = true
                continue
            } else if $arg == "-e" or $arg == "--echo" {
                $echo_only = true
                continue
            } else if $arg == "-x" or $arg == "--remove" {
                $remove = true
                continue
            } else if $arg == "-c" or $arg == "--current" {
                $current_only = true
                continue
            } else if $arg == "-r" or $arg == "--rank" {
                $method = "rank"
                continue
            } else if $arg == "-t" or $arg == "--recent" {
                $method = "time"
                continue
            } else if $arg == "-h" or $arg == "--help" {
                print 'Usage: z [-l|-e|-x|-c|-r|-t] [pattern ...]'
                return
            } else if ($arg | str starts-with "-") {
                error make { msg: $"z: unknown option ($arg)" }
            }
        }
        $terms = ($terms | append $arg)
    }

    let has_zoxide = (has "zoxide")
    if $has_zoxide and ($remove == false) and ($current_only == false) and ($method == "frecency") {
        if $list or (($args | length) == 0) {
            ^zoxide query -l -- ...$terms
            return
        }
        let query_terms = $terms
        let result = (do { ^zoxide query -- ...$query_terms } | complete)
        if $result.exit_code != 0 {
            let err = ($result.stderr | str trim)
            if ($err | str length) > 0 {
                error make { msg: $err }
            }
            error make { msg: "zoxide query failed" }
        }
        let match = ($result.stdout | lines | first | default "")
        if ($match | str length) == 0 {
            error make { msg: "zoxide returned no match" }
        }
        if $echo_only {
            print $match
        } else {
            cd $match
        }
        return
    }

    let datafile = (__nurc_z_datafile)

    if $remove {
        let target = if ($terms | is-not-empty) { $terms | first } else { $env.PWD | into string }
        if not (__nurc_z_remove $datafile $target) {
            error make { msg: $"z: cannot remove from ($datafile)" }
        }
        return
    }

    let datafile_kind = (try { ($datafile | path expand) | path type } catch { "" })
    if $datafile_kind != "file" {
        error make { msg: $"z: no database at ($datafile)" }
    }

    let entries = (__nurc_z_read_entries $datafile)
    let now = (date now | format date "%s" | into int)
    let pwd = ($env.PWD | into string)
    mut rows = []

    for entry in $entries {
        if not (__nurc_z_is_dir $entry.path) {
            continue
        }
        if $current_only and not (__nurc_z_within $entry.path $pwd) {
            continue
        }
        let haystack = ($entry.path | str lowercase)
        mut matched = true
        for term in $terms {
            if not ($haystack | str contains ($term | str lowercase)) {
                $matched = false
            }
        }
        if not $matched {
            continue
        }
        let dx = if $now > $entry.time { $now - $entry.time } else { 0 }
        let score = if $method == "rank" {
            $entry.rank
        } else if $method == "time" {
            $entry.time | into float
        } else {
            10000 * $entry.rank * (3.75 / ((0.0001 * $dx + 1) + 0.25))
        }
        $rows = ($rows | append { score: $score, path: $entry.path })
    }

    let sorted = ($rows | sort-by score path)
    if $list or (($args | length) == 0) {
        let tab = (char tab)
        for row in $sorted {
            let score = (__nurc_z_num $row.score)
            print $"($score)($tab)($row.path)"
        }
        return
    }

    if ($sorted | is-empty) {
        error make { msg: "z: no matching directory" }
    }
    let best = ($sorted | last)
    if $echo_only {
        print $best.path
    } else {
        cd $best.path
    }
}

if $nu.is-interactive {
    let existing = ($env.config.hooks.pre_prompt | default [])
    $env.config.hooks.pre_prompt = ($existing | append { try { __nurc_z_add } catch { } })
}
