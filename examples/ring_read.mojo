"""Submit one read of a file given as an argument and check its result."""

from std.sys import argv

from io_uring import Fd, IoUring, Read
from mojix.errno import Errno


def main() raises:
    var args = argv()
    guard len(args) == 2 else:
        raise Error("usage: ring_read.mojo FILE")
    with open(args[1], "r") as file:
        var buffer = List[UInt8](length=64, fill=0)
        var ring = IoUring(sq_entries=8)

        # 1. Take a free submission entry and describe the operation.
        var sq = ring.sq()
        guard sq else:
            raise Error("submission queue is full")
        _ = (
            Read(sq.__next__(), Fd.borrow(file), Span(buffer))
            .offset(0)
            .user_data(42)
        )

        # 2. Submit it and wait for one completion.
        _ = ring.submit_and_wait(wait_nr=1)

        # 3. A failed operation has a negative errno in `res`. It doesn't raise.
        for cqe in ring.cq(wait_nr=0):
            guard cqe.res >= 0 else:
                raise Error(
                    t"request {cqe.user_data}:"
                    t" {Errno(negated_errno=Int16(cqe.res))}"
                )
            print("request", cqe.user_data, "read", cqe.res, "bytes")

        # The kernel uses the buffer until the completion arrives. The file
        # stays open until the end of this block.
        _ = buffer^
