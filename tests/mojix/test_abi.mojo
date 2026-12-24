"""Check Linux x86-64 io_uring UAPI sizes and representative field offsets."""

from std.sys import align_of, size_of
from std.testing import assert_equal
from io_uring.mm import Region
from mojix.io_uring import (
    Cqe,
    CQE16,
    CQE32,
    IoUringParams,
    Sqe,
    SQE64,
    SQE128,
)
from mojix.mm import MapFlags


def main() raises:
    comptime assert size_of[IoUringParams]() == 120
    comptime assert size_of[Sqe[SQE64]]() == 64
    comptime assert size_of[Sqe[SQE128]]() == 128
    comptime assert size_of[Cqe[CQE16]]() == 16
    comptime assert size_of[Cqe[CQE32]]() == 32
    comptime assert align_of[Sqe[SQE64]]() == 8
    comptime assert align_of[Cqe[CQE16]]() == 8

    var params = IoUringParams()
    var start = Int(Pointer(to=params))
    assert_equal(Int(Pointer(to=params.sq_off)) - start, 40)
    assert_equal(Int(Pointer(to=params.cq_off)) - start, 80)

    # SAFETY: two page-aligned zero-filled regions outlive these references.
    var a = Region.private(len=128, flags=MapFlags())
    var b = Region.private(len=32, flags=MapFlags())
    ref sqe = a.unsafe_mut_ptr[Sqe[SQE128]]()[]
    ref cqe = b.unsafe_mut_ptr[Cqe[CQE32]]()[]
    start = Int(Pointer(to=sqe))
    assert_equal(Int(Pointer(to=sqe.fd)) - start, 4)
    assert_equal(Int(Pointer(to=sqe.user_data)) - start, 32)
    assert_equal(Int(Pointer(to=sqe.addr3_or_optval_or_cmd)) - start, 48)
    assert_equal(Int(Pointer(to=sqe._big_sqe)) - start, 64)
    start = Int(Pointer(to=cqe))
    assert_equal(Int(Pointer(to=cqe.res)) - start, 8)
    assert_equal(Int(Pointer(to=cqe.flags)) - start, 12)
    assert_equal(Int(Pointer(to=cqe._big_cqe)) - start, 16)
