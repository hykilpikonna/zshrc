#!/bin/sh
# Launch a command in a detached session so it survives Nushell exiting.
# Usage: detach.sh command [args...]

if command -v setsid >/dev/null 2>&1 && setsid -f true >/dev/null 2>&1; then
    exec setsid -f "$@" </dev/null >/dev/null 2>&1
fi

# macOS has no setsid(1); Perl's POSIX::setsid with a handshake avoids races.
if command -v perl >/dev/null 2>&1; then
    exec perl -MPOSIX -e '
        my ($r, $w);
        pipe($r, $w) or exit 1;
        my $pid = fork();
        exit 1 unless defined $pid;
        if ($pid) { close($w); sysread($r, my $b, 1); exit 0 }
        close($r);
        POSIX::setsid();
        open(STDIN, "<", "/dev/null");
        open(STDOUT, ">", "/dev/null");
        open(STDERR, ">", "/dev/null");
        syswrite($w, "x");
        close($w);
        exec @ARGV;
        exit 127;
    ' -- "$@" </dev/null >/dev/null 2>&1
fi

exit 1
