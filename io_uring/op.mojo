from mojix.ctypes import c_void
from mojix.net.types import (
    SocketAddr,
    SocketAddrMut,
    SocketAddrV4,
    RecvFlags,
    SendFlags,
    SocketFlags,
)
from mojix.io import ReadWriteFlags
from mojix.io_uring import (
    Sqe,
    SQE,
    SQE128,
    addr3_struct,
    IoUringOp,
    IoUringSqeFlags,
    IoUringSendFlags,
)
from mojix.fd import NoFd, Fd, IoUringFileDescriptor, UnsafeFd
from mojix.utils import _size_eq
from std.memory import Pointer


@inline(.always)
def _reset(mut sqe: Sqe, op: IoUringOp, flags: IoUringSqeFlags, fd: UnsafeFd):
    """Set the operation and clear every other field.

    Entries are reused, and the kernel reads fields the operation doesn't set.
    """
    sqe.opcode = op
    sqe.flags = flags
    sqe.ioprio = 0
    sqe.fd = fd
    sqe.off_or_addr2_or_cmd_op = 0
    sqe.addr_or_splice_off_in_or_msgring_cmd = 0
    sqe.len_or_poll_flags = 0
    sqe.op_flags = 0
    sqe.user_data = 0
    sqe.buf_index_or_buf_group = 0
    sqe.personality = 0
    sqe.splice_fd_in_or_file_index_or_optlen_or_addr_len = 0
    sqe.addr3_or_optval_or_cmd = addr3_struct()

    comptime if sqe.type is SQE128:
        sqe._big_sqe = sqe.Array(0)


@inline(.always)
def _nop_data[
    type: SQE, origin: MutOrigin
](ref[origin] sqe: Sqe[type]) -> ref[origin] Sqe[type]:
    _reset(sqe, IoUringOp.NOP, IoUringSqeFlags.CQE_SKIP_SUCCESS, NoFd)
    return sqe


# These reset the entry again because a caller may build a second operation on
# an entry it has already claimed.
@inline(.always)
def _prep_rw[
    Fd: IoUringFileDescriptor
](mut sqe: Sqe, op: IoUringOp, fd: Fd, addr: UInt64, len: UInt32):
    _reset(sqe, op, Fd.SQE_FLAGS, fd.unsafe_fd())
    sqe.addr_or_splice_off_in_or_msgring_cmd = addr
    sqe.len_or_poll_flags = len


@inline(.always)
def _prep_addr[
    Fd: IoUringFileDescriptor
](mut sqe: Sqe, op: IoUringOp, fd: Fd, addr: UInt64, addr_len: UInt64):
    _reset(sqe, op, Fd.SQE_FLAGS, fd.unsafe_fd())
    sqe.off_or_addr2_or_cmd_op = addr_len
    sqe.addr_or_splice_off_in_or_msgring_cmd = addr


@inline(.always)
def _span_len(span: Span[UInt8, _]) -> UInt:
    """Clamp a length to the entry's 32-bit field.

    A short transfer is already a valid result, unlike a truncated length.
    """
    return UInt(min(len(span), Int(UInt32.max)))


trait SqeAttrs:
    def user_data(var self, value: UInt64) -> Self:
        ...

    def personality(var self, value: UInt16) -> Self:
        ...

    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        ...


trait Operation(Movable, SqeAttrs):
    ...


struct Accept[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Accept a new connection on a socket, equivalent to `accept4(2)`."""

    comptime SINCE = 5.5

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor
    ](out self, ref[Self.origin] sqe: Sqe[Self.type], fd: Fd):
        _prep_addr(sqe, IoUringOp.ACCEPT, fd, 0, 0)
        self.sqe = Pointer(to=sqe)

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
        Addr: SocketAddrMut,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        ref unsafe_addr: Addr,
    ):
        self = Self(
            sqe,
            fd,
            unsafe_addr.addr_unsafe_ptr(),
            unsafe_addr.len_unsafe_ptr(),
        )

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        addr_unsafe_ptr: Pointer[c_void, MutUntrackedOrigin],
        addr_len_unsafe_ptr: Pointer[c_void, MutUntrackedOrigin],
    ):
        _prep_addr(
            sqe,
            IoUringOp.ACCEPT,
            fd,
            UInt64(Int(addr_unsafe_ptr)),
            UInt64(Int(addr_len_unsafe_ptr)),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^

    @inline(.nodebug)
    def socket_flags(var self, flags: SocketFlags) -> Self:
        _size_eq[type_of(flags), UInt32]()
        self.sqe[].op_flags = flags.bits()
        return self^


struct Connect[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Connect a socket, equivalent to `connect(2)`."""

    comptime SINCE = 5.5

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor, Addr: SocketAddr
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        *,
        ref unsafe_addr: Addr,
    ):
        _prep_addr(
            sqe,
            IoUringOp.CONNECT,
            fd,
            UInt64(Int(unsafe_addr.addr_unsafe_ptr())),
            UInt64(Addr.ADDR_LEN),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^


struct Nop[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Do not perform any I/O.
    A no-op is more useful than may appear at first glance.
    For example, you could set `IOSQE_IO_DRAIN_BIT` using `sqe_flags()`,
    to use the no-op to know when the ring is idle before acting
    on a kill signal. Also this is useful for testing the performance
    of the `io_uring` implementation itself.
    """

    comptime SINCE = 5.1

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__(out self, ref[Self.origin] sqe: Sqe[Self.type]):
        _prep_rw(
            sqe,
            IoUringOp.NOP,
            Fd(unsafe_fd=NoFd),
            0,
            0,
        )
        self.sqe = Pointer(to=sqe)

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^


struct Read[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Read, equivalent to `pread(2)`."""

    comptime SINCE = 5.6

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        unsafe_ptr: MutPointer[c_void, _],
        len: UInt,
    ):
        _prep_rw(
            sqe,
            IoUringOp.READ,
            fd,
            UInt64(Int(unsafe_ptr)),
            UInt32(len),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        span: MutSpan[UInt8, _],
    ):
        """Fill at most `len(span)` bytes of `span`.

        The entry stores a raw address, so keep the memory alive and
        unused until the completion arrives.
        """
        self = Self(sqe, fd, span.unsafe_ptr(), _span_len(span))

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^

    @inline(.nodebug)
    def ioprio(var self, value: UInt16) -> Self:
        self.sqe[].ioprio = value
        return self^

    @inline(.nodebug)
    def offset(var self, value: UInt64) -> Self:
        self.sqe[].off_or_addr2_or_cmd_op = value
        return self^

    @inline(.nodebug)
    def rw_flags(var self, flags: ReadWriteFlags) -> Self:
        _size_eq[type_of(flags), UInt32]()
        self.sqe[].op_flags = flags.bits()
        return self^

    @inline(.nodebug)
    def buf_group(var self, value: UInt16) -> Self:
        self.sqe[].buf_index_or_buf_group = value
        return self^


struct Recv[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Receive a message from a socket, equivalent to `recv(2)`."""

    comptime SINCE = 5.6

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        unsafe_ptr: MutPointer[c_void, _],
        len: UInt,
    ):
        _prep_rw(
            sqe,
            IoUringOp.RECV,
            fd,
            UInt64(Int(unsafe_ptr)),
            UInt32(len),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        span: MutSpan[UInt8, _],
    ):
        """Fill at most `len(span)` bytes of `span`.

        The entry stores a raw address, so keep the memory alive and
        unused until the completion arrives.
        """
        self = Self(sqe, fd, span.unsafe_ptr(), _span_len(span))

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^

    @inline(.nodebug)
    def recv_flags(var self, flags: RecvFlags) -> Self:
        _size_eq[type_of(flags), UInt32]()
        self.sqe[].op_flags = flags.bits()
        return self^

    @inline(.nodebug)
    def buf_group(var self, value: UInt16) -> Self:
        self.sqe[].buf_index_or_buf_group = value
        return self^


struct Send[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Send a message on a socket, equivalent to `send(2)`."""

    comptime SINCE = 5.6

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        unsafe_ptr: ImmPointer[c_void, _],
        len: UInt,
    ):
        _prep_rw(
            sqe,
            IoUringOp.SEND,
            fd,
            UInt64(Int(unsafe_ptr)),
            UInt32(len),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        span: ImmSpan[UInt8, _],
    ):
        """Transfer at most `len(span)` bytes out of `span`.

        The entry stores a raw address, so keep the memory alive and
        unchanged until the completion arrives.
        """
        self = Self(sqe, fd, span.unsafe_ptr(), _span_len(span))

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^

    @inline(.nodebug)
    def send_flags(var self, flags: SendFlags) -> Self:
        _size_eq[type_of(flags), UInt32]()
        self.sqe[].op_flags = flags.bits()
        return self^


struct SendZc[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Send a zerocopy message on a socket, equivalent to `send(2)`."""

    comptime SINCE = 6.0

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        unsafe_ptr: ImmPointer[c_void, _],
        len: UInt,
    ):
        _prep_rw(
            sqe,
            IoUringOp.SEND_ZC,
            fd,
            UInt64(Int(unsafe_ptr)),
            UInt32(len),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        span: ImmSpan[UInt8, _],
    ):
        """Transfer at most `len(span)` bytes out of `span`.

        The entry stores a raw address, so keep the memory alive and
        unchanged until the notification completion arrives.
        """
        self = Self(sqe, fd, span.unsafe_ptr(), _span_len(span))

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^

    @inline(.nodebug)
    def send_flags(var self, flags: SendFlags) -> Self:
        _size_eq[type_of(flags), UInt32]()
        self.sqe[].op_flags = flags.bits()
        return self^

    @inline(.nodebug)
    def buf_index(var self, value: UInt16) -> Self:
        self.sqe[].buf_index_or_buf_group = value
        return self^

    @inline(.nodebug)
    def send_flags(var self, flags: IoUringSendFlags) -> Self:
        _size_eq[type_of(flags), UInt16]()
        self.sqe[].ioprio = flags.bits()
        return self^


struct Write[type: SQE, origin: MutOrigin](Operation, RegisterPassable):
    """Write, equivalent to `pwrite(2)`."""

    comptime SINCE = 5.6

    var sqe: Pointer[Sqe[Self.type], Self.origin]

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        unsafe_ptr: ImmPointer[c_void, _],
        len: UInt,
    ):
        _prep_rw(
            sqe,
            IoUringOp.WRITE,
            fd,
            UInt64(Int(unsafe_ptr)),
            UInt32(len),
        )
        self.sqe = Pointer(to=sqe)

    @inline(.always)
    def __init__[
        Fd: IoUringFileDescriptor,
    ](
        out self,
        ref[Self.origin] sqe: Sqe[Self.type],
        fd: Fd,
        span: ImmSpan[UInt8, _],
    ):
        """Transfer at most `len(span)` bytes out of `span`.

        The entry stores a raw address, so keep the memory alive and
        unchanged until the completion arrives.
        """
        self = Self(sqe, fd, span.unsafe_ptr(), _span_len(span))

    @inline(.nodebug)
    def user_data(var self, value: UInt64) -> Self:
        self.sqe[].user_data = value
        return self^

    @inline(.nodebug)
    def personality(var self, value: UInt16) -> Self:
        self.sqe[].personality = value
        return self^

    @inline(.nodebug)
    def sqe_flags(var self, flags: IoUringSqeFlags) -> Self:
        self.sqe[].flags |= flags
        return self^

    @inline(.nodebug)
    def ioprio(var self, value: UInt16) -> Self:
        self.sqe[].ioprio = value
        return self^

    @inline(.nodebug)
    def offset(var self, value: UInt64) -> Self:
        self.sqe[].off_or_addr2_or_cmd_op = value
        return self^

    @inline(.nodebug)
    def rw_flags(var self, flags: ReadWriteFlags) -> Self:
        _size_eq[type_of(flags), UInt32]()
        self.sqe[].op_flags = flags.bits()
        return self^
