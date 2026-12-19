# Git helpers.

def --wrapped git [...args] {
    let user = ($env | get -o GIT_USER | default '')
    if ($user | is-empty) {
        ^git ...$args
    } else {
        let email = ($env | get -o GIT_EMAIL | default '')
        ^git -c $"user.name=($user)" -c $"user.email=($email)" -c commit.gpgsign=false ...$args
    }
}

def --wrapped commit [...args] {
    if ($args | is-empty) {
        git commit
    } else {
        git commit -m ($args | str join ' ')
    }
}

def --wrapped commitall [...args] {
    git add .
    commit ...$args
}

alias commita = commitall

def --wrapped compush [...args] {
    commitall ...$args
    git push
}

def __nurc_python [] {
    if (has python3) { return 'python3' }
    if (has python) { return 'python' }
    null
}

def __nurc_git_script [name: string] {
    let scr = ($env | get -o SCR | default '')
    if ($scr | is-empty) { return null }
    let script = ($scr | path join 'bin' $name)
    if ($script | path exists) {
        if (($script | path type) == 'dir') { return null }
        return $script
    }
    null
}

def --wrapped clone [...args] {
    let clone_script = (__nurc_git_script 'clone')
    if ($clone_script | is-not-empty) {
        let python = (__nurc_python)
        if ($python | is-not-empty) {
            ^$python $clone_script ...$args
            return
        }
    }
    ^git clone ...$args
}

def --env git-id [user?: string, email?: string] {
    $env.GIT_USER = ($user | default '')
    $env.GIT_EMAIL = ($email | default '')
}

def __nurc_git_id_list [alias: string] {
    let script = (__nurc_git_script 'git-id-list')
    let python = (__nurc_python)
    if (($script | is-not-empty) and ($python | is-not-empty)) {
        ^$python $script get $alias | complete
    } else if (has git-id-list) {
        ^git-id-list get $alias | complete
    } else {
        error make --unspanned {msg: 'git-id-list is not installed.'}
    }
}

def --env git-ida [alias: string] {
    let result = (__nurc_git_id_list $alias)
    if $result.exit_code != 0 {
        let stderr = ($result.stderr | str trim)
        let msg = if ($stderr | is-empty) { 'git-id-list failed.' } else { $stderr }
        error make --unspanned {msg: $msg}
    }

    let parts = ($result.stdout | str trim | lines)
    if ($parts | length) < 2 {
        error make --unspanned {msg: 'git-id-list did not return user and email.'}
    }
    git-id ($parts | get 0) ($parts | get 1)
}

def git-require-clean [] {
    let inside = (^git rev-parse --is-inside-work-tree | complete)
    if $inside.exit_code != 0 {
        error make --unspanned {msg: 'Not inside a git worktree.'}
    }

    let status = (^git status --porcelain | complete)
    if $status.exit_code != 0 {
        let stderr = ($status.stderr | str trim)
        let msg = if ($stderr | is-empty) { 'Could not read git status.' } else { $stderr }
        error make --unspanned {msg: $msg}
    }

    if ($status.stdout | str trim | is-not-empty) {
        let short = (^git status --short | complete)
        if ($short.stdout | is-not-empty) {
            print -n $short.stdout
        }
        error make --unspanned {msg: 'Workspace is not clean.'}
    }
}

def git-ref-exists [ref: string]: nothing -> bool {
    let result = (^git rev-parse --verify --quiet $ref | complete)
    $result.exit_code == 0
}

def git-main-branch [] {
    let remote_head = (^git symbolic-ref --quiet --short refs/remotes/origin/HEAD | complete)
    if $remote_head.exit_code == 0 {
        let head = ($remote_head.stdout | str trim)
        if ($head | is-not-empty) {
            return ($head | str replace --regex '^origin/' '')
        }
    }

    for branch in [main master trunk develop] {
        if (git-ref-exists $"refs/heads/($branch)") {
            return $branch
        }
        if (git-ref-exists $"refs/remotes/origin/($branch)") {
            return $branch
        }
    }

    error make --unspanned {msg: 'Could not determine main branch.'}
}

def git-update-main [main_branch?: string] {
    let branch = if ($main_branch | default '' | is-empty) {
        git-main-branch
    } else {
        $main_branch
    }

    ^git checkout $branch
    ^git pull --ff-only
}

def git-fetch-main [main_branch?: string] {
    let branch = if ($main_branch | default '' | is-empty) {
        git-main-branch
    } else {
        $main_branch
    }

    let refspec = $"+refs/heads/($branch):refs/remotes/origin/($branch)"
    let result = (^git fetch origin $refspec | complete)
    if $result.exit_code != 0 {
        let stderr = ($result.stderr | str trim)
        let msg = if ($stderr | is-empty) { 'git fetch failed.' } else { $stderr }
        error make --unspanned {msg: $msg}
    }
    if ($result.stderr | is-not-empty) {
        print -n --stderr $result.stderr
    }
    if ($result.stdout | is-not-empty) {
        print -n $result.stdout
    }
    $branch
}

def br [branch: string] {
    git-require-clean

    if ((git-ref-exists $"refs/heads/($branch)") or (git-ref-exists $"refs/remotes/origin/($branch)")) {
        ^git checkout $branch
        return
    }

    let main_branch = (git-main-branch)
    git-update-main $main_branch
    ^git checkout -b $branch
}

def bru [] {
    let current = (^git symbolic-ref --quiet --short HEAD | complete)
    let current_branch = ($current.stdout | str trim)
    if (($current.exit_code != 0) or ($current_branch | is-empty)) {
        error make --unspanned {msg: 'Could not determine current branch.'}
    }

    git-require-clean

    let main_branch = (git-main-branch)
    if $current_branch == $main_branch {
        error make --unspanned {msg: $"Already on ($main_branch)."}
    }

    git-update-main $main_branch
    ^git checkout $current_branch
    ^git rebase $main_branch
}

def brup [] {
    let current = (^git symbolic-ref --quiet --short HEAD | complete)
    let current_branch = ($current.stdout | str trim)
    if (($current.exit_code != 0) or ($current_branch | is-empty)) {
        error make --unspanned {msg: 'Could not determine current branch.'}
    }

    git-require-clean

    let main_branch = (git-fetch-main)
    ^git merge $"refs/remotes/origin/($main_branch)"
}

module __nurc_git_env {
    export alias add = git add
    export alias bisect = git bisect
    export alias branch = git branch
    export alias checkout = git checkout
    export alias commit = git commit
    export alias diff = git diff
    export alias fetch = git fetch
    export alias grep = git grep
    export alias init = git init
    export alias log = git log
    export alias merge = git merge
    export alias pull = git pull
    export alias push = git push
    export alias rebase = git rebase
    export alias reset = git reset
    export alias restore = git restore
    export alias show = git show
    export alias stash = git stash
    export alias tag = git tag
    export alias grm = git rm
    export alias gmv = git mv
    export alias st = git status
    export alias git-unenv = overlay hide git-env
}

alias git-env = overlay use __nurc_git_env as git-env

def --env git-unenv [] {
    # No-op when inactive; the git-env overlay replaces this with overlay hide.
}
