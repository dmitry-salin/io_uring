from io_uring.mm import Region
from mojix.io_uring import Cqe, CQE16
from mojix.mm import MapFlags


def main() raises:
    var mem = Region.private(len=UInt(CQE16.size), flags=MapFlags())
    ref entry = mem.unsafe_mut_ptr[Cqe[CQE16]]()[]
    _ = entry.cmd()
