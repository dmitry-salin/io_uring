from std.io import FileHandle
from std.memory import Pointer
from std.tempfile import TemporaryDirectory
from std.testing import assert_equal

from io_uring import Fd, IoUring, Read, Write
from mojix.io_uring import Sqe, SQE64


def check_reads(mut file: FileHandle, mut first: UInt8, mut last: Int16) raises:
    var fd = Fd.borrow(file)
    var ring = IoUring[](sq_entries=4)
    var sq = ring.sq()
    # The first request spans EOF. Its unused byte should remain zero.
    _ = (
        Read(sq.__next__(), fd, Pointer(to=last).unsafe_bitcast[UInt8](), 2)
        .offset(5)
        .user_data(2)
    )
    _ = Read(sq.__next__(), fd, Pointer(to=first), 1).offset(1).user_data(1)
    assert_equal(ring.submit_and_wait(wait_nr=2), 2)
    var seen: UInt64 = 0
    for cqe in ring.cq(wait_nr=0):
        assert_equal(cqe.res, 1)
        assert_equal(seen & cqe.user_data, 0)
        seen |= cqe.user_data
    assert_equal(seen, 3)
    assert_equal(file.seek(0, 1), 0)


def check_write(directory: String) raises:
    var path = directory + "/written.bin"
    var file = open(path, "w")
    var ring = IoUring(sq_entries=1)
    var sq = ring.sq()
    # Static bytes are immutable, so this needs a read-only parameter.
    _ = Write(sq.__next__(), Fd.borrow(file), "payload".as_bytes()).offset(0)
    assert_equal(ring.submit_and_wait(wait_nr=1), 1)
    for cqe in ring.cq(wait_nr=0):
        assert_equal(cqe.res, 7)
    file^.close()
    with open(path, "r") as reader:
        assert_equal(reader.read(), "payload")


def check_long_span_is_clamped() raises:
    var ring = IoUring(sq_entries=2)
    var byte: UInt8 = 0
    # SAFETY: the entries are only inspected, never submitted.
    var long = Span(unsafe_ptr=Pointer(to=byte), length=(1 << 32) + 5)
    var fd = Fd(unsafe_fd=0)
    var sq = ring.sq()
    ref entry: Sqe[SQE64] = sq.__next__()
    _ = Read(entry, fd, long)
    assert_equal(entry.len_or_poll_flags, UInt32.max)
    _ = Write(entry, fd, long)
    assert_equal(entry.len_or_poll_flags, UInt32.max)


def main() raises:
    check_long_span_is_clamped()
    with TemporaryDirectory() as directory:
        check_write(directory)
        var path = directory + "/offsets.bin"
        with open(path, "w") as writer:
            writer.write("abcdef")
        with open(path, "r") as reader:
            var first: UInt8 = 0
            var last: Int16 = 0
            check_reads(reader, first, last)
            assert_equal(first, 98)
            assert_equal(last, 102)
