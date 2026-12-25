from io_uring import Fd, IoUring, Recv
from mojix.io import ReadWriteFlags
from mojix.io_uring import (
    IoUringAcceptFlags,
    IoUringCqeFlags,
    IoUringEnterFlags,
    IoUringFeatureFlags,
    IoUringFsyncFlags,
    IoUringPollFlags,
    IoUringRecvFlags,
    IoUringRegisterFlags,
    IoUringSendFlags,
    IoUringSetupFlags,
    IoUringSqeFlags,
    IoUringSqFlags,
)
from mojix.flags import BitFlags
from mojix.mm import MapFlags, ProtFlags
from mojix.net.types import RecvFlags, SendFlags, SocketFlags
from std.sys import size_of
from std.testing import assert_equal, assert_false, assert_true


def check[F: BitFlags](a: F, b: F) raises:
    comptime assert size_of[F]() == size_of[Scalar[F.dtype]]()
    var both = a | b
    assert_equal(both.bits(), a.bits() | b.bits())
    assert_true(both & a == a)
    assert_true(both.contains(a) and both.contains(both))
    assert_true(a.contains(F()))
    assert_true(a != both and not a.contains(both))
    assert_true(both)
    assert_false(F())
    assert_false(a & b)
    var grown = F()
    grown |= a
    grown |= b
    assert_true(grown == both)


def main() raises:
    check(ReadWriteFlags.DSYNC, ReadWriteFlags.NOWAIT)
    check(MapFlags.PRIVATE, MapFlags.POPULATE)
    check(ProtFlags.READ, ProtFlags.WRITE)
    check(SocketFlags.NONBLOCK, SocketFlags.CLOEXEC)
    check(SendFlags.DONTWAIT, SendFlags.NOSIGNAL)
    check(RecvFlags.DONTWAIT, RecvFlags.PEEK)
    check(IoUringSetupFlags.SQE128, IoUringSetupFlags.CQE32)
    check(IoUringFeatureFlags.NODROP, IoUringFeatureFlags.EXT_ARG)
    check(IoUringSqFlags.CQ_OVERFLOW, IoUringSqFlags.TASKRUN)
    check(IoUringEnterFlags.GETEVENTS, IoUringEnterFlags.EXT_ARG)
    check(IoUringSqeFlags.IO_LINK, IoUringSqeFlags.ASYNC)
    check(IoUringCqeFlags.BUFFER, IoUringCqeFlags.MORE)
    check(IoUringPollFlags.ADD_MULTI, IoUringPollFlags.ADD_LEVEL)
    check(IoUringSendFlags.POLL_FIRST, IoUringSendFlags.FIXED_BUF)
    check(IoUringRecvFlags.POLL_FIRST, IoUringRecvFlags.MULTISHOT)
    # These types name a single flag.
    check(IoUringRegisterFlags.REGISTER_USE_REGISTERED_RING, {bits = 1})
    check(IoUringFsyncFlags.DATASYNC, {bits = 2})
    check(IoUringAcceptFlags.MULTISHOT, {bits = 2})

    comptime combined = RecvFlags.PEEK | RecvFlags.DONTWAIT
    comptime assert combined.bits() == 66
    var ring = IoUring(sq_entries=1)
    var byte = List[UInt8](length=1, fill=0)
    var sq = ring.sq()
    ref entry = sq.__next__()
    _ = Recv(entry, Fd(unsafe_fd=0), Span(byte)).recv_flags(combined)
    assert_equal(entry.op_flags, 66)
