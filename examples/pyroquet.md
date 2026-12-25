# Reading Parquet footers in Pyroquet

Pyroquet, a Parquet library, needs a file's leading magic
and its trailer first. Those reads are independent, so they share a batch. The
footer's position depends on the trailer, so it takes a second call on the same
reader. Pyroquet must still open files where io_uring is blocked, so it allows
fallback.

```mojo
var reader = PositionedReader(allow_fallback=True)
ref [magic, tail] = reader.read_many_exact_at(
    file, [FileRange(0, 4), FileRange(Int64(size) - 8, 8)]
)
# Check both magic values, decode footer_size from the tail, and check it
# against the file bounds and allocation limit. Only then read the footer.
var footer_offset = Int64(size) - 8 - Int64(footer_size)
var bytes = reader.read_exact_at(file, footer_offset, Int(footer_size))
```

[pyroquet.patch](pyroquet.patch) contains this change and a page-header
integration. The column cursor reuses one reader for bounded header lookahead,
then seeks to the parsed payload offset so the next sequential payload read
starts at the right byte.

The patch applies to Pyroquet commit `3e8b352`. With the two checkouts side by
side, build io_uring, then run these from the Pyroquet checkout:

```sh
git apply ../io_uring/examples/pyroquet.patch
pixi run mojo run -I ../io_uring/build -I src tests/inspect_footer.mojo input.parquet
```
