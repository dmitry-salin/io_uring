#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
bash scripts/test_compile_fail.sh
bash scripts/test_syscall_memory.sh
for test in tests/mojix/test_*.mojo tests/io_uring/test_*.mojo; do
    pixi run mojo run -D ASSERT=all -I . -I tests "$test"
done
for example in examples/*.mojo; do
    pixi run mojo run -D ASSERT=all -I . "$example" README.md
done
