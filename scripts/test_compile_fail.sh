#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

expect_failure() {
    local source="tests/compile_fail/$1.mojo"
    if pixi run mojo build -I . "$source" -o "$tmp/probe" >"$tmp/log" 2>&1; then
        echo "Unexpected compilation success for $source" >&2
        exit 1
    fi
    if ! grep -Fq "$2" "$tmp/log"; then
        cat "$tmp/log" >&2
        exit 1
    fi
}

expect_failure buf_consumed "use of uninitialized value 'buf'"
expect_failure buf_ring_deleted "value 'buffers' cannot be consumed"
expect_failure buf_ring_outlives_ring "use of uninitialized value 'ring'"
expect_failure buf_readonly "expression must be mutable"
expect_failure sqe64 "constraint failed: cmd() requires SQE128"
expect_failure cqe16 "constraint failed: cmd() requires CQE32"
expect_failure sqe_alias "aliasing values passed mutably"
expect_failure fd_consumed "use of uninitialized value 'owner'"
