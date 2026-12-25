from mojix.errno import Errno
from mojix.net.socket import socket, bind, listen
from mojix.net.types import AddrFamily, SocketType, SocketAddrV4
from mojix.timespec import Timespec
from io_uring import Accept, IoUring, Recv, Send, WaitArg
from mojix.fd import OwnedFd
from std.ffi import external_call
from std.testing import assert_equal, assert_raises


def test_accept_timeout() raises:
    var ring = IoUring[](sq_entries=8)

    var fd = socket(AddrFamily.INET, SocketType.STREAM)
    bind(fd, SocketAddrV4(0, 0, 0, 0, port=1111))
    listen(fd, backlog=64)

    var sq = ring.sq()
    if sq:
        _ = Accept(sq.__next__(), fd)
    else:
        raise "no available sqes"

    assert_equal(ring.submit_and_wait(wait_nr=0), 1)

    var ts = Timespec(tv_sec=0, tv_nsec=100000000)
    with assert_raises(contains=String(Errno.ETIME)):
        _ = ring.cq(wait_nr=1, arg=WaitArg(ts).as_enter_arg())

    _ = fd^


def test_send_and_receive_spans() raises:
    var fds = Array[Int32, 2](fill=-1)
    comptime AF_UNIX = Int32(1)
    comptime SOCK_STREAM = Int32(1)
    assert_equal(
        external_call["socketpair", Int32](
            AF_UNIX, SOCK_STREAM, Int32(0), Pointer(to=fds)
        ),
        0,
    )
    var a = OwnedFd[False](unsafe_fd=fds[0])
    var b = OwnedFd[False](unsafe_fd=fds[1])
    var received = List[UInt8](length=8, fill=0)
    var ring = IoUring(sq_entries=2)
    var sq = ring.sq()
    _ = Recv(sq.__next__(), b, Span(received)[1:]).user_data(1)
    _ = Send(sq.__next__(), a, "hello".as_bytes()).user_data(2)
    assert_equal(ring.submit_and_wait(wait_nr=2), 2)
    for cqe in ring.cq(wait_nr=0):
        assert_equal(cqe.res, 5)
    assert_equal(received, [UInt8(0), 104, 101, 108, 108, 111, 0, 0])
    _ = a^
    _ = b^


def main() raises:
    test_accept_timeout()
    test_send_and_receive_spans()
