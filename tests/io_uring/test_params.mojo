from io_uring.params import CQ_ENTRIES_MAX, SQ_ENTRIES_MAX, Entries
from mojix.errno import Errno
from mojix.io_uring import IoUringParams, IoUringSetupFlags
from std.testing import assert_equal, assert_true


def check_rejected(sq_entries: UInt32, params: IoUringParams) raises:
    try:
        _ = Entries(sq_entries=sq_entries, params=params)
    except err:
        assert_true(err is Errno.EINVAL)
    else:
        raise Error("invalid entries were accepted")


def main() raises:
    var params = IoUringParams()
    var entries = Entries(sq_entries=5, params=params)
    assert_equal(entries.sq_entries, 8)
    assert_equal(entries.cq_entries, 16)
    entries = Entries(sq_entries=SQ_ENTRIES_MAX, params=params)
    assert_equal(entries.sq_entries, SQ_ENTRIES_MAX)

    # Rounding up any request above 2^31 overflows, so check the limit first.
    check_rejected(0, params)
    check_rejected(SQ_ENTRIES_MAX + 1, params)
    check_rejected(UInt32.max, params)
    params.flags = IoUringSetupFlags.CQSIZE
    params.cq_entries = UInt32.max
    check_rejected(1, params)
    params.cq_entries = 4
    check_rejected(8, params)

    params.flags |= IoUringSetupFlags.CLAMP
    params.cq_entries = UInt32.max
    entries = Entries(sq_entries=UInt32.max, params=params)
    assert_equal(entries.sq_entries, SQ_ENTRIES_MAX)
    assert_equal(entries.cq_entries, CQ_ENTRIES_MAX)
