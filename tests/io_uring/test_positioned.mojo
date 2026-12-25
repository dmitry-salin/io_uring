from std.ffi import external_call
from std.io.file import FileHandle
from std.os import remove, rmdir
from std.tempfile import mkdtemp
from std.testing import assert_equal, assert_false, assert_raises, assert_true

from io_uring import FileRange, PositionedReader


def check_reads(
    mut reader: PositionedReader, mut file: FileHandle, path: String
) raises:
    _ = file.seek(3)
    ref [first, last] = reader.read_many_exact_at(
        file, [FileRange(0, 2), FileRange(4, 2)]
    )
    assert_equal(first, [UInt8(97), 98])
    assert_equal(last, [UInt8(101), 102])
    assert_equal(reader.read_exact_at(file, 1, 3), [UInt8(98), 99, 100])
    assert_equal(len(reader.read_exact_at(file, Int64.max, 0)), 0)
    assert_equal(len(reader.read_many_exact_at(file, [])), 0)

    var ranges = List[FileRange]()
    for i in range(99):
        ranges.append(FileRange(Int64(i % 5), 2))
    ranges.append(FileRange(20, 0))
    var buffers = reader.read_many_exact_at(file, Span(ranges))
    for i in range(99):
        assert_equal(buffers[i], [UInt8(97 + i % 5), UInt8(98 + i % 5)])
    assert_equal(len(buffers[99]), 0)
    buffers[0][0] = 0
    assert_equal(buffers[5][0], 97)

    # Queue the failing range beside valid reads, then reuse the same ring.
    ranges[0] = FileRange(6, 2)
    with assert_raises(
        contains="offset 6, length 2: unexpected EOF after 0 bytes"
    ):
        _ = reader.read_many_exact_at(file, Span(ranges))
    assert_equal(reader.read_exact_at(file, 0, 2), [UInt8(97), 98])
    with assert_raises(
        contains="offset 5, length 3: unexpected EOF after 1 byte"
    ):
        _ = reader.read_exact_at(file, 5, 3)

    var write_only = open(path, "a")
    with assert_raises(contains="offset 0, length 2: errno 9"):
        _ = reader.read_many_exact_at(
            write_only, [FileRange(0, 2), FileRange(3, 1)]
        )
    assert_equal(reader.read_exact_at(file, 4, 1), [UInt8(101)])

    with assert_raises(contains="offset -1, length 0"):
        _ = reader.read_exact_at(file, -1, 0)
    with assert_raises(contains="offset 0, length -1"):
        _ = reader.read_exact_at(file, 0, -1)
    with assert_raises(contains="end offset overflows"):
        _ = reader.read_exact_at(file, Int64.max, 1)
    # Must reject the entire batch before allocating the first buffer.
    with assert_raises(contains="total batch length overflows"):
        _ = reader.read_many_exact_at(
            file, [FileRange(0, Int.max), FileRange(0, 1)]
        )
    assert_equal(file.seek(0, 1), 3)
    assert_equal(file.read_bytes(1), [UInt8(100)])


def check_into(mut reader: PositionedReader, mut file: FileHandle) raises:
    _ = file.seek(4)
    var requests = List[FileRange]()
    var expected = List[UInt8]()
    for i in range(103):
        var pos = (i * 17) % 5
        var n = i % 3
        requests.append(FileRange(Int64(pos), n))
        for j in range(n):
            expected.append(UInt8(97 + pos + j))
    var n = len(expected)
    assert_equal(FileRange.total_bytes(Span(requests)), n)
    var data = List[UInt8](length=n + 4, fill=37)
    var dst = Span(data)[2 : 2 + n]
    # Validate the last range and the full destination before submitting.
    with assert_raises(contains="Destination length"):
        reader.read_many_into_at(file, Span(requests), dst[: n - 1])
    with assert_raises(contains="Destination length"):
        reader.read_many_into_at(file, Span(requests), Span(data))
    var saved = requests[101]
    requests[101] = FileRange(Int64.max, 2)
    with assert_raises(contains="overflows"):
        reader.read_many_into_at(file, Span(requests), dst)
    with assert_raises(contains="negative"):
        reader.read_into_at(file, -1, dst[:0])
    for v in data:
        assert_equal(v, 37)
    requests[101] = FileRange(5, 2)
    for _ in range(3):
        with assert_raises(contains="unexpected EOF after 1 byte"):
            reader.read_many_into_at(file, Span(requests), dst)
        reader.read_into_at(file, 2, dst[:4])
        assert_equal(dst[0], 99)
        assert_equal(dst[3], 102)
        # Reuse the same ring through the original owning API.
        assert_equal(reader.read_exact_at(file, 1, 1), [UInt8(98)])
    requests[101] = saved
    reader.read_many_into_at(file, Span(requests), dst)
    reader.read_into_at(file, Int64.max, dst[:0])
    reader.read_many_into_at(file, Span(requests)[:0], dst[:0])
    for i in range(n):
        assert_equal(dst[i], expected[i])
    for i in [0, 1, n + 2, n + 3]:
        assert_equal(data[i], 37)
    assert_equal(file.seek(0, 1), 4)


def check_chunk_boundary(mut reader: PositionedReader, path: String) raises:
    # A marker on each side of the kernel request boundary checks both the
    # destination displacement and the positioned offset on the next request.
    comptime chunk = 1024 * 1024
    var writer = open(path, "w")
    writer.write("x")
    _ = writer.seek(chunk)
    writer.write("AB")
    writer^.close()
    var file = open(path, "r")
    var bytes = reader.read_exact_at(file, 1, chunk + 1)
    assert_equal(len(bytes), chunk + 1)
    assert_equal(bytes[0], 0)
    assert_equal(bytes[chunk - 1], 65)
    assert_equal(bytes[chunk], 66)
    var flat = List[UInt8](length=chunk + 5, fill=29)
    var ranges: Array[FileRange, 3] = [
        FileRange(chunk + 1, 1),
        FileRange(1, chunk + 1),
        FileRange(0, 1),
    ]
    reader.read_many_into_at(file, Span(ranges), Span(flat)[1 : chunk + 4])
    assert_equal(flat[0], 29)
    assert_equal(flat[1], 66)
    for i in range(len(bytes)):
        if flat[i + 2] != bytes[i]:
            raise Error("Bad offset in caller-owned range")
    assert_equal(flat[chunk + 3], 120)
    assert_equal(flat[chunk + 4], 29)


def check_large_ranges(mut reader: PositionedReader, path: String) raises:
    # 41 pieces refill the 32 slots, and the last piece is short.
    comptime chunk = 1024 * 1024
    comptime size = 40 * chunk + 12345
    var data = List[UInt8](length=size, fill=0)
    for i in range(size):
        # Bytes that repeat at neither the piece nor the queue length.
        data[i] = UInt8((i * 31 + (i >> 11)) & 255)
    var writer = open(path, "w")
    writer.write_bytes(data)
    writer^.close()
    var file = open(path, "r")

    var ranges: Array[FileRange, 4] = [
        FileRange(size - 5, 5),
        FileRange(3, size - 3),
        FileRange(9, 0),
        FileRange(chunk - 1, 2 * chunk),
    ]
    var separate = reader.read_many_exact_at(file, Span(ranges))
    var n = FileRange.total_bytes(Span(ranges))
    var flat = List[UInt8](length=n + 2, fill=29)
    reader.read_many_into_at(file, Span(ranges), Span(flat)[1 : n + 1])
    var at = 1
    for i in range(len(ranges)):
        var pos = Int(ranges[i].offset)
        var length = ranges[i].length
        assert_equal(len(separate[i]), length)
        for j in range(length):
            if separate[i][j] != data[pos + j] or flat[at + j] != data[pos + j]:
                raise Error(t"wrong byte {j} in range {i}")
        at += length
    assert_equal(flat[0], 29)
    assert_equal(flat[n + 1], 29)

    # Pieces past the end fail in the same round as the short one. The error
    # must still give the position where the file ends.
    var expected = String(t"unexpected EOF after {size - 7} bytes")
    with assert_raises(contains=expected):
        _ = reader.read_exact_at(file, 7, size + 5 * chunk)
    with assert_raises(contains=expected):
        _ = reader.read_many_exact_at(
            file, [FileRange(0, 1), FileRange(7, size + 5 * chunk)]
        )
    assert_equal(reader.read_exact_at(file, 0, 1)[0], data[0])


def check_fallback(file: FileHandle) raises:
    # With no descriptors to spare, the kernel really refuses a new ring.
    comptime RLIMIT_NOFILE = Int32(7)
    var limit = Array[UInt64, 2](fill=0)
    if external_call["getrlimit", Int32](RLIMIT_NOFILE, Pointer(to=limit)):
        raise Error("getrlimit failed")
    var saved = limit[0]
    limit[0] = 0
    if external_call["setrlimit", Int32](RLIMIT_NOFILE, Pointer(to=limit)):
        raise Error("setrlimit failed")
    var refused = String()
    try:
        _ = PositionedReader()
    except err:
        refused = String(err)
    var reader: PositionedReader
    try:
        reader = PositionedReader(allow_fallback=True)
    finally:
        limit[0] = saved
        _ = external_call["setrlimit", Int32](RLIMIT_NOFILE, Pointer(to=limit))
    assert_true("io_uring setup failed" in refused)
    assert_equal(reader.method(), "pread")
    guard case .some(reason) = reader.fallback_reason() else:
        raise Error("fallback did not record a reason")
    assert_true(reason in refused)
    assert_equal(reader.read_exact_at(file, 1, 2), [UInt8(98), 99])


def main() raises:
    var directory = mkdtemp()
    var path = directory + "/reads"
    try:
        var writer = open(path, "w")
        writer.write("abcdef")
        writer^.close()
        var file = open(path, "r")
        var sync = PositionedReader.synchronous()
        check_reads(sync, file, path)
        var ring = PositionedReader()
        check_reads(ring, file, path)
        assert_equal(sync.method(), "pread")
        assert_equal(ring.method(), "uring")
        assert_false(ring.fallback_reason())
        assert_false(sync.fallback_reason())
        check_fallback(file)
        check_into(sync, file)
        check_into(ring, file)
        check_chunk_boundary(sync, path)
        check_chunk_boundary(ring, path)
        check_large_ranges(sync, path)
        check_large_ranges(ring, path)
    finally:
        remove(path)
        rmdir(directory)
