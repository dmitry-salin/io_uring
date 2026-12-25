# io_uring

Linux [`io_uring`](https://man7.org/linux/man-pages/man7/io_uring.7.html) for
Mojo. The library has two entry points:

- **`PositionedReader`** reads exact byte ranges from a file, many at a time.
  Start here if you want bytes from a file.
- **`IoUring`** is a thin, typed layer over the kernel's submission and
  completion queues. Use it for sockets, writes, or control over batching.

This is a fork of [dmitry-salin/io_uring](https://github.com/dmitry-salin/io_uring).

## Requirements

- Linux on x86-64 or aarch64, kernel 5.6 or later for reads
- Mojo 1.3.0
- A host that permits io_uring. Many container sandboxes block it.

Some features need a newer kernel. See [kernel versions](#kernel-versions).

## Install

Install [Pixi](https://pixi.sh), then build the packages from a checkout:

```sh
git clone https://github.com/Str-Gen/io_uring.git
cd io_uring
pixi run build
```

This writes `io_uring.mojoc`, `mojix.mojoc` and `linux_raw.mojoc` to `build/`.
Your program needs all three, so pass that directory to Mojo:

```sh
mojo run -I path/to/io_uring/build your_program.mojo
```

## Read ranges from a file

```mojo
from io_uring import FileRange, PositionedReader


def main() raises:
    var file = open("README.md", "r")
    var reader = PositionedReader()

    # One range, returned as a List[UInt8].
    var start = reader.read_exact_at(file, 0, 8)

    # Several ranges in one batch, returned in request order.
    ref [a, b] = reader.read_many_exact_at(
        file, [FileRange(0, 4), FileRange(16, 32)]
    )
    print(len(start), len(a), len(b))
```

[examples/read_ranges.mojo](examples/read_ranges.mojo) is a longer version you
can run on any file:

```sh
pixi run mojo run -I . examples/read_ranges.mojo README.md
```

There are four read methods. Choose by the number of ranges and by who owns the
memory:

| | New memory | Your memory |
| --- | --- | --- |
| **One range** | `read_exact_at(file, offset, length)` | `read_into_at(file, offset, span)` |
| **Many ranges** | `read_many_exact_at(file, ranges)` | `read_many_into_at(file, ranges, span)` |

Offsets and lengths are both `Int`. All four:

- read every requested byte or raise. Reaching the end of the file early is an
  error, and the message gives the offset, length and reason.
- check every range before reading anything.
- leave the file cursor where it was.
- wait for every read they started before returning or raising, so you can reuse
  the reader and your memory straight away.

Create one reader and keep it, since setting up a ring costs more than a small
read. Use it from one thread at a time.

### Read into your own memory

`read_many_into_at` packs the ranges one after another in request order. The
span must be exactly the total length, which `FileRange.total_bytes` computes.
Slice a larger buffer to fit.

```mojo
var ranges: Array[FileRange, 2] = [FileRange(4, 3), FileRange(0, 4)]
var n = FileRange.total_bytes(Span(ranges))
var arena = List[UInt8](length=1024, fill=0)
reader.read_many_into_at(file, Span(ranges), Span(arena)[:n])
```

If a read fails, the span may be partly filled, so discard its contents. If an
accelerator shares the memory, finish its work on the span before refilling it.

### When io_uring isn't available

| Constructor | Without io_uring |
| --- | --- |
| `PositionedReader()` | Raises |
| `PositionedReader(allow_fallback=True)` | Uses `pread64` and records why |
| `PositionedReader.synchronous()` | Always uses `pread64` |

`reader.method()` returns `"uring"` or `"pread"`. After a fallback,
`reader.fallback_reason()` holds the setup error. The choice is made once, when
the reader is created. A read that fails later always raises.

### How reads are split

The reader splits ranges into pieces of at most 1 MiB and keeps up to 32 in
flight, taking the next pieces as others finish. One large range is therefore
read in parallel, and there's no need to split it yourself. `pread64` reads one
piece at a time.

## Use a ring directly

Take a submission entry, describe an operation, submit it, then read the
completion. This is the core of
[examples/ring_read.mojo](examples/ring_read.mojo):

```mojo
from io_uring import Fd, IoUring, Read

var file = open("README.md", "r")
var buffer = List[UInt8](length=64, fill=0)
var ring = IoUring(sq_entries=8)

var sq = ring.sq()
guard sq else:
    raise Error("submission queue is full")
_ = (
    Read(sq.__next__(), Fd.borrow(file), Span(buffer))
    .offset(0)
    .user_data(42)
)

_ = ring.submit_and_wait(wait_nr=1)

for cqe in ring.cq(wait_nr=0):
    guard cqe.res >= 0 else:
        raise Error(t"errno {-cqe.res}")
    print("request", cqe.user_data, "read", cqe.res, "bytes")

# The kernel uses both until the completion arrives.
_ = buffer^
file^.close()
```

Things to know:

- **Failed operations don't raise.** They complete with a negative errno in
  `cqe.res`. `submit_and_wait` and `cq` raise if the system call itself fails.
  The error is an `Errno`, so you can write
  `except e: if e is Errno.ETIME: ...` with `Errno` from `mojix.errno`.
- **Completions arrive in any order.** Set `user_data` to tell them apart.
- **Transfers can be short.** `cqe.res` is the byte count, which may be less
  than you asked for. One operation moves at most 4 GiB, so a longer span is
  always short.
- **You keep memory and files alive.** The operation stores a raw address, which
  Mojo doesn't track. Hold on to the buffer and the open file until the
  completion arrives.
- **Submitting without waiting** is `submit_and_wait(wait_nr=0)`.

The operations are `Accept`, `Connect`, `Nop`, `Read`, `Recv`, `Send`,
`SendZc` and `Write`. `Read` and `Recv` take a mutable span, and the sending
operations accept a read-only one. `Fd.borrow(file)` gives the descriptor of an
open file, and sockets come from `mojix.net.socket`. The [tests](tests/io_uring) show timeouts, sockets and
provided buffers.

### Setup options

```mojo
from io_uring import IoUring, Params
from mojix.io_uring import IoUringSetupFlags

var params = Params()
params.flags |= IoUringSetupFlags.NO_SQARRAY
var ring = IoUring(sq_entries=128, params=params)
```

- Use each ring from one thread at a time.
- `SINGLE_ISSUER` limits submission to one task. `DEFER_TASKRUN` requires it,
  and that task must also do the waiting.
- `SQPOLL` isn't supported.

`IoUring[is_registered=True](sq_entries=16)` creates a ring with a registered
descriptor instead of an ordinary one. Create, use and destroy it on the same OS
thread. Its two memory regions are limited to 2 MiB each, and a region over
4 KiB needs a free 2 MiB huge page. It assumes 4 KiB pages, which some aarch64
kernels don't use.

### Provided buffers

With a buffer ring from `ring.create_buf_ring`, the kernel picks a buffer for
each completion. `buf.data()` borrows the received bytes as a span and `len(buf)`
is their count. Dropping the buffer returns it to the kernel. Call
`buf^.into_index()` to keep it out of circulation instead.

Dropping the buffer ring unregisters it and frees its memory. Mojo drops a value
after its last use, so end with `buf_ring^.unregister()`, which also reports a
failure, once every operation that uses the group has completed. The compiler
rejects moving the `IoUring` while its buffer ring is still in use.

`unsafe_buf` trusts you to pass a completion that owns the selected buffer and a
byte count that fits it.

## Kernel versions

| Feature | Linux |
| --- | --- |
| Rings, with a single shared mapping | 5.4 |
| `Read`, `Write`, `Send`, `Recv`, `PositionedReader` | 5.6 |
| Waiting with a timeout (`WaitArg`) | 5.11 |
| Skipping completions for successful operations | 5.17 |
| Provided buffer rings, `SQE128` and `CQE32` | 5.19 |
| `SendZc` | 6.0 |
| `is_registered=True` | 6.5 |
| `NO_SQARRAY` | 6.6 |

See [io_uring_setup(2)](https://man7.org/linux/man-pages/man2/io_uring_setup.2.html)
and [io_uring_enter(2)](https://man7.org/linux/man-pages/man2/io_uring_enter.2.html)
for the details.

## Development

```sh
pixi run build
pixi run test
pixi run test-package
```

The tests submit real kernel operations and need Linux 6.6 for full coverage. On
an older kernel they print `SKIPPED` for each feature it lacks.
`test` also runs the examples, and `test-package` checks the built packages.

| Package | Contents |
| --- | --- |
| `io_uring` | Rings, operations and `PositionedReader` |
| `mojix` | Typed wrappers for system calls, descriptors and sockets |
| `linux_raw` | Linux constants, structures and raw system calls |

[examples/pyroquet.md](examples/pyroquet.md) shows the reader in a Parquet
library. The Mojo migration incorporates compatibility work from
[Conobi's Mojo 0.26 port](https://github.com/Conobi/mojo-io-uring/tree/da7e527).

## License

Apache License v2.0 with LLVM Exceptions. See [LICENSE](LICENSE).
