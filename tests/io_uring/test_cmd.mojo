from io_uring.mm import Region
from mojix.io_uring import Cqe, CQE32, Sqe, SQE128
from mojix.mm import MapFlags
from mojix.utils import DTypeArray
from std.testing import assert_equal


def main() raises:
    var mem = Region.private(len=160, flags=MapFlags())
    ref sqe = mem.unsafe_mut_ptr[Sqe[SQE128]]()[]
    ref cmd = sqe.cmd()
    cmd = DTypeArray[DType.uint8, 80](255)
    assert_equal(sqe.addr3_or_optval_or_cmd.addr3, UInt64.max)
    assert_equal(sqe.addr3_or_optval_or_cmd.__pad2[0], UInt64.max)
    assert_equal(sqe._big_sqe[0], 255)
    assert_equal(sqe._big_sqe[63], 255)

    ref cqe = (
        mem.unsafe_mut_ptr[UInt8]()
        .unsafe_offset(128)
        .unsafe_bitcast[Cqe[CQE32]]()[]
    )
    cqe._big_cqe = type_of(cqe._big_cqe)(11)
    ref extra = cqe.cmd()
    assert_equal(extra[0], 11)
    assert_equal(extra[1], 11)
