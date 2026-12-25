"""Check that bind sees the address as it was when the call was made."""

from mojix.fd import OwnedFd
from mojix.net.socket import bind, socket
from mojix.net.types import (
    AddrFamily,
    SocketAddrStorV4,
    SocketAddrV4,
    SocketType,
)
from std.ffi import external_call
from std.testing import assert_equal, assert_true


def port_of(fd: OwnedFd[False]) raises -> UInt16:
    """Return the bound port in network byte order."""
    var addr = SocketAddrStorV4()
    var length = UInt32(16)
    var rc = external_call["getsockname", Int32](
        fd.unsafe_fd(), Pointer(to=addr), Pointer(to=length)
    )
    assert_equal(rc, 0)
    return addr.addr.sin_port


def test_reused_address_storage() raises:
    # Pick two free ports first, so that the test can't clash with a service.
    var first = socket(AddrFamily.INET, SocketType.STREAM)
    var second = socket(AddrFamily.INET, SocketType.STREAM)
    bind(first, SocketAddrV4(127, 0, 0, 1, port=0))
    bind(second, SocketAddrV4(127, 0, 0, 1, port=0))
    var port_a = port_of(first)
    var port_b = port_of(second)
    assert_true(port_a != port_b)
    _ = first^
    _ = second^

    # Both calls read the same storage. If the compiler believes that bind
    # reads no memory, the first port is an overwritten store that it can drop.
    var a = socket(AddrFamily.INET, SocketType.STREAM)
    var b = socket(AddrFamily.INET, SocketType.STREAM)
    var addr = SocketAddrStorV4(SocketAddrV4(127, 0, 0, 1, port=0))
    addr.addr.sin_port = port_a
    bind(a, addr)
    addr.addr.sin_port = port_b
    bind(b, addr)
    assert_equal(port_of(a), port_a)
    assert_equal(port_of(b), port_b)


def main() raises:
    test_reused_address_storage()
