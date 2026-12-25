#!/usr/bin/env bash
# A system call that is passed a pointer must tell the compiler that it touches
# memory. Today's optimizer happens to assume so anyway, so no run of the
# program shows a missing constraint. Check the generated code instead.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for source in tests/mojix/test_bind.mojo tests/io_uring/test_buf.mojo; do
    pixi run mojo build -I . -I tests --emit llvm "$source" -o "$tmp/out.ll"
    grep -E 'asm (sideeffect )?"(syscall|svc)' "$tmp/out.ll" >"$tmp/calls"
    # Without this the check would pass if the calls stopped being recognized.
    grep -Eq '\(.*ptr ' "$tmp/calls"
    if grep -E '\(.*ptr ' "$tmp/calls" | grep -Fv '~{memory}'; then
        echo "System calls above are passed a pointer without ~{memory}" >&2
        exit 1
    fi
done
