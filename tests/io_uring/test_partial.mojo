"""Drain a published queue whose prefix has already reached the kernel."""

from std.testing import assert_equal, assert_raises
from io_uring import FileRange, IoUring
from io_uring.op import Nop
from io_uring.positioned import _advance, _complete_round, _Slot
from mojix.errno import Errno
from mojix.io_uring import NO_ENTER_ARG, IoUringEnterFlags


def stalled(ring: IoUring[], pending: UInt32) -> Int64:
    return 0


def denied(ring: IoUring[], pending: UInt32) -> Int64:
    return Int64(Errno.EACCES.id)


def check_progress() raises:
    var request = FileRange(17, 7)
    var done = 0
    _advance(request, 2, done)
    _advance(request, Int(Errno.EINTR.id), done)
    _advance(request, 1, done)
    assert_equal(done, 3)
    with assert_raises(contains="unexpected EOF after 3 bytes"):
        _advance(request, 0, done)
    with assert_raises(contains=String(t"errno {-Errno.ECANCELED.id}")):
        _advance(request, Int(Errno.ECANCELED.id), done)
    with assert_raises(contains="completion exceeds remaining bytes"):
        _advance(request, 5, done)
    assert_equal(done, 3)
    _advance(request, 4, done)
    assert_equal(done, 7)


def check_suffix[
    submit: def(IoUring[], UInt32) thin -> Int64
](mut ring: IoUring[], prefix: Int, expected: Int) raises:
    var sq = ring.sq()
    for i in range(8):
        # Results are indexed by user_data, not submission order.
        _ = Nop(sq.__next__()).user_data(UInt64(7 - i))
    assert_equal(ring._sq.flush(), 8)
    if prefix:
        assert_equal(
            ring.enter(
                to_submit=UInt32(prefix),
                min_complete=0,
                flags=IoUringEnterFlags(),
                arg=NO_ENTER_ARG,
            ),
            UInt32(prefix),
        )
    var slots = List[_Slot](length=8, fill=_Slot())
    for ref slot in slots:
        slot.result = 1
    _complete_round[submit](ring, 8, Span(slots))
    for i in range(8):
        assert_equal(slots[7 - i].result, 0 if i < prefix else expected)
    assert_equal(len(ring.sq()), 8)
    assert_equal(len(ring.cq(wait_nr=0)), 0)


def main() raises:
    check_progress()
    var ring = IoUring[](sq_entries=8)
    for prefix in [1, 3, 5, 7, 8]:
        var sq = ring.sq()
        for i in range(8):
            _ = Nop(sq.__next__()).user_data(UInt64(i))
        assert_equal(ring._sq.flush(), 8)
        assert_equal(
            ring.enter(
                to_submit=UInt32(prefix),
                min_complete=0,
                flags=IoUringEnterFlags(),
                arg=NO_ENTER_ARG,
            ),
            UInt32(prefix),
        )
        var slots = List[_Slot](length=8, fill=_Slot())
        for ref slot in slots:
            slot.result = -1
        _complete_round(ring, 8, Span(slots))
        for slot in slots:
            assert_equal(slot.result, 0)
        assert_equal(len(ring.sq()), 8)
        assert_equal(len(ring.cq(wait_nr=0)), 0)

    # Real prefixes with injected submission failures for the suffix.
    for prefix in [0, 3, 7, 1, 0, 5]:
        check_suffix[stalled](ring, prefix, Int(Errno.EIO.id))
        check_suffix[denied](ring, prefix, Int(Errno.EACCES.id))
    var final = ring.sq()
    _ = Nop(final.__next__()).user_data(0)
    var status = List[_Slot](length=1, fill=_Slot())
    status[0].result = -1
    _complete_round(ring, 1, Span(status))
    assert_equal(status[0].result, 0)
