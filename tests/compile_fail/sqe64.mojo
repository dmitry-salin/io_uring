from io_uring.mm import Region
from mojix.io_uring import Sqe, SQE64
from mojix.mm import MapFlags


def main() raises:
    var mem = Region.private(len=UInt(SQE64.size), flags=MapFlags())
    ref entry = mem.unsafe_mut_ptr[Sqe[SQE64]]()[]
    _ = entry.cmd()
