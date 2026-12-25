from .syscalls import _socket, _bind, _listen
from .types import (
    Backlog,
    AddrFamily,
    SocketType,
    SocketFlags,
    Protocol,
    SocketAddr,
    SocketAddrStor,
    SocketAddrV4,
)
from mojix.errno import Errno
from mojix.fd import OwnedFd, FileDescriptor


@inline(.always)
def socket(
    domain: AddrFamily,
    type: SocketType,
) raises Errno -> OwnedFd[False]:
    """Creates a socket.
    [Linux]: https://man7.org/linux/man-pages/man2/socket.2.html.
    """
    return _socket(domain, type, SocketFlags(), Protocol())


@inline(.always)
def socket(
    domain: AddrFamily,
    type: SocketType,
    protocol: Protocol,
) raises Errno -> OwnedFd[False]:
    """Creates a socket.
    [Linux]: https://man7.org/linux/man-pages/man2/socket.2.html.
    """
    return _socket(domain, type, SocketFlags(), protocol)


@inline(.always)
def socket(
    domain: AddrFamily,
    type: SocketType,
    flags: SocketFlags,
    protocol: Protocol,
) raises Errno -> OwnedFd[False]:
    """Creates a socket.
    [Linux]: https://man7.org/linux/man-pages/man2/socket.2.html.
    """
    return _socket(domain, type, flags, protocol)


@inline(.always)
def bind[
    Fd: FileDescriptor, Addr: SocketAddrStor
](fd: Fd, ref addr: Addr) raises Errno:
    """Binds a socket to an address.
    [Linux]: https://man7.org/linux/man-pages/man2/bind.2.html.
    """
    var stor = addr.addr_stor()
    _bind(fd, stor)


@inline(.always)
def bind[
    Fd: FileDescriptor, Addr: SocketAddr
](fd: Fd, ref addr: Addr) raises Errno:
    """Binds a socket to an address.
    [Linux]: https://man7.org/linux/man-pages/man2/bind.2.html.
    """
    _bind(fd, addr)


@inline(.always)
def listen[Fd: FileDescriptor](fd: Fd, backlog: Backlog) raises Errno:
    """Enables listening for incoming connections.
    [Linux]: https://man7.org/linux/man-pages/man2/listen.2.html.
    """
    _listen(fd, backlog)
