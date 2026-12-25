from .types import (
    Backlog,
    AddrFamily,
    SocketType,
    SocketFlags,
    Protocol,
    SocketAddr,
)
from mojix.ctypes import c_int
from mojix.utils import _size_eq
from mojix.fd import UnsafeFd, OwnedFd, FileDescriptor
from mojix.errno import Errno, unsafe_decode_result, unsafe_decode_none
from linux_raw.utils import is_x86_64
from linux_raw.x86_64.general import __NR_socket, __NR_bind, __NR_listen
from linux_raw.x86_64.syscall import syscall


@inline(.always)
def _socket(
    domain: AddrFamily,
    type: SocketType,
    flags: SocketFlags,
    protocol: Protocol,
) raises Errno -> OwnedFd[False]:
    comptime assert is_x86_64()
    _size_eq[SocketType, c_int]()
    _size_eq[SocketFlags, c_int]()
    _size_eq[Protocol, c_int]()

    var res = syscall[__NR_socket, Scalar[DType.int64], uses_memory=False](
        UInt32(domain.id), type.id | flags.bits(), protocol
    )
    return OwnedFd[False](unsafe_fd=unsafe_decode_result[DType.int32](res))


@inline(.always)
def _bind[
    Fd: FileDescriptor, Addr: SocketAddr
](fd: Fd, ref addr: Addr) raises Errno:
    comptime assert is_x86_64()

    # The kernel reads the address, so the writes to it must happen first.
    var res = syscall[__NR_bind, Scalar[DType.int64]](
        fd.fd(), addr.addr_unsafe_ptr(), Addr.ADDR_LEN
    )
    unsafe_decode_none(res)


@inline(.always)
def _listen[Fd: FileDescriptor](fd: Fd, backlog: Backlog) raises Errno:
    comptime assert is_x86_64()
    _size_eq[Backlog, c_int]()

    var res = syscall[__NR_listen, Scalar[DType.int64], uses_memory=False](
        fd.fd(), backlog
    )
    unsafe_decode_none(res)
