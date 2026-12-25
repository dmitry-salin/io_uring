from io_uring import IoUring, WaitArg
from mojix.errno import Errno
from mojix.fd import Fd
from mojix.net.socket import listen, socket
from mojix.net.types import AddrFamily, SocketType
from mojix.timespec import Timespec
from std.testing import assert_equal, assert_raises, assert_true


def test_match_a_wrapper_error() raises:
    var caught = False
    try:
        listen(Fd(unsafe_fd=1 << 30), backlog=1)
    except err:
        # err is an Errno, so no text needs parsing.
        caught = err is Errno.EBADF
    assert_true(caught)


def test_match_a_ring_timeout() raises:
    var ring = IoUring(sq_entries=1)
    var ts = Timespec(tv_sec=0, tv_nsec=1000)
    var caught = False
    try:
        _ = ring.cq(wait_nr=1, arg=WaitArg(ts).as_enter_arg())
    except err:
        caught = err is Errno.ETIME
    assert_true(caught)


def test_untyped_callers_see_the_number() raises:
    def untyped() raises:
        listen(Fd(unsafe_fd=1 << 30), backlog=1)

    var text = String()
    try:
        untyped()
    except err:
        text = String(err)
    assert_equal(text, "-9")


def main() raises:
    test_match_a_wrapper_error()
    test_match_a_ring_timeout()
    test_untyped_callers_see_the_number()
    assert_equal(Errno.EXFULL.id, -54)
