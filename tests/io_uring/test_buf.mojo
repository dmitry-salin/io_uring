from mojix.fd import Fd
from mojix.io_uring import (
    IoUringBufReg,
    IoUringCqeFlags,
    IoUringRegisterOp,
    IoUringSqeFlags,
)
from mojix.mm import Advice, madvise
from io_uring import IoUring
from io_uring.buf import Buf, flags_to_index
from io_uring.op import Read
from std.io import RawFileDescriptor
from std.tempfile import TemporaryDirectory
from std.testing import assert_equal, assert_raises, assert_true


def test_flags_to_index() raises:
    var flags = IoUringCqeFlags(2298576896)
    var index = flags_to_index(flags)
    assert_equal(index, 35073)


def check_payload(buf: Buf) raises:
    var data = buf.data()
    assert_equal(len(data), 17)
    assert_equal(data[16], 42)


def test_buf_into_index[is_registered: Bool]() raises:
    var ring = IoUring[is_registered=is_registered](sq_entries=16)
    var buf_ring = ring.create_buf_ring(bgid=0, entries=128, entry_size=1024)
    assert_equal(buf_ring._tail, 128)

    var buf_ring_ptr = buf_ring[]
    var buf = buf_ring_ptr.unsafe_buf(flags=IoUringCqeFlags(0), len=17)
    var data = buf.data()
    assert_equal(len(data), len(buf))
    data[16] = 42
    check_payload(buf)
    var index = buf^.into_index()
    assert_equal(index, 0)

    assert_equal(buf_ring._tail, 128)
    buf_ring^.unregister()


def test_dropped_ring_frees_its_group[is_registered: Bool]() raises:
    var ring = IoUring[is_registered=is_registered](sq_entries=16)
    for _ in range(3):
        var buf_ring = ring.create_buf_ring(bgid=5, entries=8, entry_size=64)
        assert_equal(buf_ring._tail, 8)


def test_read_into_selected_buffer[is_registered: Bool]() raises:
    var ring = IoUring[is_registered=is_registered](sq_entries=4)
    with TemporaryDirectory() as directory:
        var path = directory + "/selected.bin"
        with open(path, "w") as writer:
            writer.write("abcdef")
        with open(path, "r") as reader:
            var fd = Fd(unsafe_fd=RawFileDescriptor(reader)._raw())
            var buf_ring = ring.create_buf_ring(
                bgid=2, entries=4, entry_size=64
            )
            # The kernel ignores the address when it selects a buffer.
            var unused: Int8 = 0
            var sq = ring.sq()
            _ = (
                Read(sq.__next__(), fd, Pointer(to=unused), 64)
                .buf_group(2)
                .sqe_flags(IoUringSqeFlags.BUFFER_SELECT)
            )
            assert_equal(ring.submit_and_wait(wait_nr=1), 1)
            for cqe in ring.cq(wait_nr=0):
                assert_equal(cqe.res, 6)
                assert_true(cqe.flags & IoUringCqeFlags.BUFFER)
                var guard_ = buf_ring[]
                var buf = guard_.unsafe_buf(
                    flags=cqe.flags, len=UInt32(cqe.res)
                )
                assert_equal(buf.data()[0], 97)
                assert_equal(buf.data()[5], 102)
            buf_ring^.unregister()


def test_failed_unregister_leaks_memory[is_registered: Bool]() raises:
    var ring = IoUring[is_registered=is_registered](sq_entries=4)
    for explicit in [True, False]:
        var buf_ring = ring.create_buf_ring(bgid=3, entries=4, entry_size=64)
        var ptr = buf_ring._mem.ptr
        var len = buf_ring._mem.len
        # Take the group away so that the guard's own call is refused.
        var reg = IoUringBufReg(bgid=3)
        _ = ring.register(
            reg.as_register_arg(
                unsafe_opcode=IoUringRegisterOp.UNREGISTER_PBUF_RING
            )
        )
        if explicit:
            with assert_raises():
                buf_ring^.unregister()
        else:
            _ = buf_ring^
        # madvise fails with ENOMEM on an unmapped range.
        madvise(unsafe_ptr=ptr, len=len, advice=Advice.NORMAL)


def main() raises:
    test_flags_to_index()
    test_dropped_ring_frees_its_group[False]()
    test_dropped_ring_frees_its_group[True]()
    test_read_into_selected_buffer[False]()
    test_read_into_selected_buffer[True]()
    test_failed_unregister_leaks_memory[False]()
    test_failed_unregister_leaks_memory[True]()
    test_buf_into_index[False]()
    test_buf_into_index[True]()
