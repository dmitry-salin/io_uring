"""Submit one read of a file given as an argument and check its result."""

from std.io import RawFileDescriptor
from std.sys import argv

from io_uring import IoUring
from io_uring.op import Read
from mojix.errno import Errno
from mojix.fd import Fd


def main() raises:
    var args = argv()
    if len(args) != 2:
        raise Error("usage: ring_read.mojo FILE")
    var file = open(args[1], "r")
    var fd = Fd(unsafe_fd=RawFileDescriptor(file)._raw())
    var buffer = List[UInt8](length=64, fill=0)
    var ring = IoUring(sq_entries=8)

    # 1. Take a free submission entry and describe the operation.
    var sq = ring.sq()
    if not sq:
        raise Error("submission queue is full")
    _ = (
        Read(
            sq.__next__(),
            fd,
            buffer.unsafe_ptr().unsafe_bitcast[Int8](),
            UInt(len(buffer)),
        )
        .offset(0)
        .user_data(42)
    )

    # 2. Submit it and wait for one completion.
    _ = ring.submit_and_wait(wait_nr=1)

    # 3. A failed operation has a negative errno in `res`. It doesn't raise.
    for cqe in ring.cq(wait_nr=0):
        if cqe.res < 0:
            raise Error(
                t"request {cqe.user_data}: {Errno(negated_errno=Int16(cqe.res))}"
            )
        print("request", cqe.user_data, "read", cqe.res, "bytes")

    # The kernel uses both until the completion arrives.
    _ = buffer^
    file^.close()
