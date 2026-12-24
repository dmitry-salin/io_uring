# io_uring

This is a Linux [`io_uring`](https://unixism.net/loti/) userspace
interface for Mojo.

This repo includes source code for:

- linux_raw (Linux userspace API)
- mojix (I/O wrappers)
- io_uring

## Exact positioned reads

With an open `FileHandle`, use one reader for independent ranges and any reads
that depend on their contents. In Pyroquet's footer reader, `size` has already
passed the minimum file-size check.

```mojo
from io_uring import FileRange, PositionedReader

var reader = PositionedReader()
ref [magic, tail] = reader.read_many_exact_at(
    file, [FileRange(0, 4), FileRange(Int64(size) - 8, 8)]
)
```

Pyroquet checks both magic values, decodes `footer_size` from the trailer, and
checks it against the file bounds and allocation limit. Only then does it read
the body with the same reader.

```mojo
var footer_offset = Int64(size) - 8 - Int64(footer_size)
var bytes = reader.read_exact_at(file, footer_offset, Int(footer_size))
```

A single read returns an owned `List[UInt8]` that a parser can take as `bytes^`.
A batch returns an owned `List[List[UInt8]]` in request order.
`ref [magic, tail]` borrows the two buffers for inspection. Keep the outer
list and use `pop()` to move a buffer out. Overlapping and duplicate ranges
have independent buffers. Both calls preserve the file cursor.

Offsets are `Int64`, lengths are `Int`, and a zero-length range or empty batch
succeeds. The reader validates every range before allocating the output.
It continues positive short reads at the next byte and raises on premature EOF
or an OS read error. Each ring submission covers up to 32 independent reads of
at most 1 MiB each. The full returned byte count still has to fit in memory.

`PositionedReader()` owns a private ring and selects synchronous `pread64` if
ring setup fails. To require real ring I/O in a test or benchmark, construct
`PositionedReader(require_ring=True)`. To select `pread64` explicitly, use
`PositionedReader.synchronous()`. Each call finishes all submitted reads before
returning or raising, so the reader can be reused after a file error.

### Reuse caller storage

Use `read_into_at(file, offset, destination)` for a single exact span or
`read_many_into_at` to concatenate ranges in request order. The latter
validates **all** offsets and lengths and requires an exact fit before
submitting any reads. Slice a larger arena down to the requested length.

```mojo
var ranges: Array[FileRange, 2] = [FileRange(4, 3), FileRange(0, 4)]
var n = FileRange.total_bytes(Span(ranges))
var arena = List[UInt8](length=n + 2, fill=0)
reader.read_many_into_at(file, Span(ranges), Span(arena)[1 : n + 1])
reader.read_into_at(file, 0, Span(arena)[1:5])
print(reader.method())
```

The reader borrows the destination for one call. It stores only the batch
counters for reuse. After an I/O failure, discard any partial bytes. All
submitted reads have completed, so even a failed call releases the span.
For a buffer shared with an accelerator, the caller must also finish any
device reads before requesting another fill of the same range. The reader
does not register or own that memory.

### One-time consumer setup

Build the three precompiled packages from this checkout:

```sh
pixi run build
```

From a sibling Pyroquet checkout with the integration applied, compile its
footer probe in Pyroquet's own environment. The first include directory contains
`io_uring.mojoc`, `mojix.mojoc`, and `linux_raw.mojoc`.

```sh
pixi run mojo run -I ../io_uring/build -I src tests/inspect_footer.mojo input.parquet
```

The [Pyroquet consumer diff](examples/pyroquet.patch) applies to commit
`3e8b352` with `git apply ../io_uring/examples/pyroquet.patch` from that
checkout. It includes the footer changes above and a page-header integration.
The column cursor reuses one reader for bounded header lookahead, then seeks
to the parsed payload offset so the next sequential payload read starts at
the right byte. Pyroquet still determines the next page from the parsed header.

## Ring setup

`IoUring[](sq_entries=128)` opens an ordinary file descriptor and maps the
kernel-allocated rings with the SQ array enabled. `Params()` starts with no
setup flags. This path needs a host that permits io_uring and provides
`IORING_FEAT_SINGLE_MMAP` (Linux 5.4 onward). It uses no preallocated huge
pages. Individual operations and flags have their own kernel requirements.
See [io_uring_setup(2)](https://man7.org/linux/man-pages/man2/io_uring_setup.2.html).

```mojo
from io_uring import IoUring, Params
from mojix.io_uring import IoUringSetupFlags

def main() raises:
    var ring = IoUring[](sq_entries=128)
    var registered_ring = IoUring[is_registered=True](sq_entries=16)

    var params = Params()
    params.flags |= IoUringSetupFlags.NO_SQARRAY
    var ring_without_sq_array = IoUring[](sq_entries=128, params=params)
```

`is_registered=True` selects `NO_MMAP` and `REGISTERED_FD_ONLY` (Linux 6.5
onward). The fork allocates the SQEs and shared SQ/CQ region separately. Each
allocation that exceeds 4 KiB needs an available 2 MiB hugetlb page. The fork
caps each allocation at 2 MiB. Keep setup, use, and teardown on the creating
OS thread, since the registered ring index is local to that thread.
`NO_SQARRAY` is a separate opt-in (Linux 6.6 onward) for either ring type.

Use each ring from one thread at a time. `SINGLE_ISSUER` restricts submission
to one task. `DEFER_TASKRUN` requires `SINGLE_ISSUER` and puts completion waits
on that same task. `SQPOLL` remains disabled in this fork.

## Borrowing provided buffers

Use `buf.data()` in place of `buf.buf_ptr` and `len(buf)` in place of
`buf.len`. The returned `Span[UInt8, ...]` covers the completed byte count
and inherits the buffer's mutability. Finish using the span before consuming
the buffer with `buf^.into_index()` or deleting the ring. Dropping the buffer
automatically recycles its index unless you took it with `into_index()`.

When calling `unsafe_buf`, verify that the completion gives you exclusive
access to the selected buffer and that the byte count fits the entry.
The borrow tracks Mojo access. If you pass a raw address to an asynchronous
operation, keep the buffer alive until the kernel finishes using it.

## Build and test

This port targets Mojo 1.3.0 on x86-64 Linux. Install Pixi and run:

```sh
pixi run build
pixi run test
pixi run --locked test-package
```

The build writes three precompiled packages to `build/`. Pass `-I build` to
Mojo when compiling a consumer. The tests submit real kernel operations. In
addition to default setup, the full suite exercises timed waits (`EXT_ARG`,
Linux 5.11), skipped CQEs (5.17), provided buffer rings (5.19), registered
setup (6.5), and explicit `NO_SQARRAY` (6.6). Its registered-ring test uses a
small ring that fits in regular pages. See
[io_uring_enter(2)](https://man7.org/linux/man-pages/man2/io_uring_enter.2.html)
and [io_uring_register_buf_ring(3)](https://man7.org/linux/man-pages/man3/io_uring_register_buf_ring.3.html).

The migration incorporates compatibility work from
[Conobi's Mojo 0.26 port](https://github.com/Conobi/mojo-io-uring/tree/da7e527).

## License

This repository is licensed under the Apache License v2.0 with LLVM Exceptions
(see the LLVM [License](https://llvm.org/LICENSE.txt)).
