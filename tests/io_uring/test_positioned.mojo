from std.io.file import FileHandle
from std.os import remove, rmdir
from std.tempfile import mkdtemp
from std.testing import assert_equal, assert_raises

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
        var ring = PositionedReader(require_ring=True)
        check_reads(ring, file, path)
        check_chunk_boundary(sync, path)
        check_chunk_boundary(ring, path)
    finally:
        remove(path)
        rmdir(directory)
