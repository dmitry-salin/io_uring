from .mm import Region
from .utils import _atomic_store
from mojix.ctypes import c_void
from mojix.errno import Errno
from mojix.fd import OwnedFd
from mojix.io_uring import (
    IoUringBufReg,
    IoUringCqeFlags,
    IoUringRegisterOp,
    io_uring_buf,
    io_uring_register,
    IORING_CQE_BUFFER_SHIFT,
)
from mojix.mm import MapFlags
from mojix.utils import _size_eq, _align_eq
from std.sys.info import bit_width_of, size_of
from std.memory import Pointer


@inline(.always)
def flags_to_index(flags: IoUringCqeFlags) -> UInt16:
    """Return the index of the buffer that a completion selected."""
    comptime assert (
        bit_width_of[IoUringCqeFlags]() - IORING_CQE_BUFFER_SHIFT
        <= bit_width_of[UInt16]()
    )
    return UInt16(flags.bits() >> UInt32(IORING_CQE_BUFFER_SHIFT))


struct BufRing[is_registered: Bool, ring_fd: ImmOrigin](Movable):
    """Buffers registered with a ring under a group id.

    Dropping it unregisters the buffers and frees their memory. Mojo drops it
    after its last use, so keep it until every operation that selects from the
    group has completed. The ring can't be moved or destroyed before it.

    Parameters:
        is_registered: Whether the ring's descriptor is registered.
        ring_fd: The origin of the ring's descriptor.
    """

    var _fd: Pointer[OwnedFd[Self.is_registered], Self.ring_fd]
    var _mem: Region
    var _tail_ptr: Pointer[UInt16, MutUntrackedOrigin]
    var _tail: UInt16
    var _mask: UInt16
    var _buf_ptr: Pointer[c_void, MutUntrackedOrigin]
    var entries: UInt16
    var entry_size: UInt32
    var bgid: UInt16

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    @inline(.always)
    def __init__(
        out self,
        ref[Self.ring_fd] fd: OwnedFd[Self.is_registered],
        *,
        bgid: UInt16,
        entries: UInt16,
        entry_size: UInt32,
    ) raises Errno:
        _size_eq[io_uring_buf, 16]()
        _align_eq[io_uring_buf, 8]()
        var ring_size = (
            UInt(size_of[io_uring_buf]()) + UInt(entry_size)
        ) * UInt(entries)
        var mem = Region.private(len=ring_size, flags=MapFlags())

        var reg = IoUringBufReg(
            ring_addr=mem.addr(),
            ring_entries=UInt32(entries),
            bgid=bgid,
        )
        var res = io_uring_register(
            fd,
            reg.as_register_arg(
                unsafe_opcode=IoUringRegisterOp.REGISTER_PBUF_RING
            ),
        )
        debug_assert(res == 0, "failed to register buffer ring")

        self._fd = Pointer(to=fd)
        self._mem = mem^

        var ring_ptr = self._mem.unsafe_mut_ptr[io_uring_buf]()
        # Init tail.
        # [liburing]: https://github.com/axboe/liburing/blob/liburing-2.6/src/include/liburing.h#L1444.
        ring_ptr[].resv = 0

        # Derive _tail_ptr and _buf_ptr via address arithmetic on self._mem.
        # These use MutUntrackedOrigin (writes go through _atomic_store).
        var mem_base = Int(self._mem.unsafe_ptr())
        self._tail_ptr = Pointer[UInt16, MutUntrackedOrigin](
            unsafe_from_address=mem_base + 14  # offset of resv in io_uring_buf
        )
        self._tail = self._tail_ptr[]
        self._mask = entries - 1
        self._buf_ptr = Pointer[c_void, MutUntrackedOrigin](
            unsafe_from_address=mem_base
            + size_of[io_uring_buf]() * Int(entries)
        )
        self.entries = entries
        self.entry_size = entry_size
        self.bgid = bgid

        var self_ptr = self[]
        for i in range(entries):
            self_ptr.unsafe_recycle[init=True](index=UInt16(i))

    def __deinit__(deinit self):
        """Unregister the buffers and free them, or leak them on failure."""
        try:
            Self._release(self._fd[], self.bgid, self._mem^)
        except:
            pass

    def unregister(deinit self) raises Errno:
        """Unregister the buffers and free them.

        Raises:
            `Errno` if the kernel refuses. The memory is then leaked, because the
            kernel may still write to it.
        """
        Self._release(self._fd[], self.bgid, self._mem^)

    @staticmethod
    def _release(
        fd: OwnedFd[Self.is_registered], bgid: UInt16, var mem: Region
    ) raises Errno:
        var reg = IoUringBufReg(bgid=bgid)
        try:
            var res = io_uring_register(
                fd,
                reg.as_register_arg(
                    unsafe_opcode=IoUringRegisterOp.UNREGISTER_PBUF_RING
                ),
            )
            debug_assert(res == 0, "failed to unregister buffer ring")
        except err:
            mem^.leak()
            raise err

    # ===------------------------------------------------------------------===#
    # Operator dunders
    # ===------------------------------------------------------------------===#

    @inline(.always)
    def __getitem__(
        mut self,
    ) -> BufRingPtr[
        is_registered=Self.is_registered,
        ring_fd=Self.ring_fd,
        origin_of(self),
    ]:
        """Enable subscript syntax `buf_ring[]` for mutable access to the buffer ring.

        Returns:
            Pointer to the mutable buffer ring.
        """
        return self

    # ===-------------------------------------------------------------------===#
    # Methods
    # ===-------------------------------------------------------------------===#

    @inline(.always)
    def sync_tail(self):
        _atomic_store(self._tail_ptr, self._tail)


struct BufRingPtr[
    is_registered: Bool,
    ring_fd: ImmOrigin,
    //,
    ring_origin: MutOrigin,
](RegisterPassable):
    comptime Ring = BufRing[Self.is_registered, Self.ring_fd]

    var _ring: Pointer[Self.Ring, Self.ring_origin]

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    @implicit
    @inline(.always)
    def __init__(out self, ref[Self.ring_origin] ring: Self.Ring):
        self._ring = Pointer(to=ring)

    @inline(.always)
    def __deinit__(deinit self):
        self._ring[].sync_tail()

    # ===-------------------------------------------------------------------===#
    # Methods
    # ===-------------------------------------------------------------------===#

    @inline(.always)
    def unsafe_buf[
        buf_origin: MutOrigin
    ](ref[buf_origin] self, *, index: UInt16, len: UInt32) -> Buf[
        is_registered=Self.is_registered,
        ring_fd=Self.ring_fd,
        buf_origin,
        Self.ring_origin,
    ]:
        """Requires exclusive ownership of a completed buffer until recycling.
        """
        debug_assert(index < self._ring[].entries, "invalid buffer index")
        debug_assert(len <= self._ring[].entry_size, "invalid buffer length")
        var buf_ptr = self._ring[]._buf_ptr.unsafe_offset(
            UInt(index) * UInt(self._ring[].entry_size)
        )
        return Buf(
            unsafe_buf_ptr=buf_ptr,
            len=len,
            index=index,
            ring_ptr=Pointer(to=self),
        )

    @inline(.always)
    def unsafe_buf[
        buf_origin: MutOrigin
    ](ref[buf_origin] self, *, flags: IoUringCqeFlags, len: UInt32) -> Buf[
        is_registered=Self.is_registered,
        ring_fd=Self.ring_fd,
        buf_origin,
        Self.ring_origin,
    ]:
        return self.unsafe_buf(index=flags_to_index(flags), len=len)

    @inline(.always)
    def unsafe_recycle[*, init: Bool = False](mut self, *, index: UInt16):
        var slot = (
            self._ring[]
            ._mem.unsafe_mut_ptr[io_uring_buf]()
            .unsafe_offset(self._ring[]._tail & self._ring[]._mask)
        )
        slot[].addr = UInt64(
            self._ring[]._buf_ptr.unsafe_offset(
                UInt(index) * UInt(self._ring[].entry_size)
            )
        )

        slot[].bid = index

        comptime if init:
            slot[].len = self._ring[].entry_size

        self._ring[]._tail += 1

    @inline(.always)
    def unsafe_recycle(mut self, *, flags: IoUringCqeFlags):
        self.unsafe_recycle(index=flags_to_index(flags))


struct Buf[
    is_registered: Bool,
    ring_fd: ImmOrigin,
    //,
    buf_origin: MutOrigin,
    ring_origin: MutOrigin,
](RegisterPassable, Sized):
    comptime RingPtr = BufRingPtr[
        is_registered=Self.is_registered,
        ring_fd=Self.ring_fd,
        Self.ring_origin,
    ]

    var _buf_ptr: Pointer[c_void, MutUntrackedOrigin]
    var _len: UInt32
    var index: UInt16
    var _ring_ptr: Pointer[Self.RingPtr, Self.buf_origin]

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    @inline(.always)
    def __init__(
        out self,
        *,
        unsafe_buf_ptr: Pointer[c_void, MutUntrackedOrigin],
        len: UInt32,
        index: UInt16,
        ring_ptr: Pointer[Self.RingPtr, Self.buf_origin],
    ):
        self._buf_ptr = unsafe_buf_ptr
        self._len = len
        self.index = index
        self._ring_ptr = ring_ptr

    @inline(.always)
    def __deinit__(deinit self):
        self._ring_ptr[].unsafe_recycle(index=self.index)

    @inline(.always)
    def __len__(self) -> Int:
        return Int(self._len)

    @inline(.always)
    def data[o: Origin](ref[o] self) -> Span[UInt8, o]:
        """Borrow the completed bytes until this buffer is consumed or recycled.
        """
        # SAFETY: `self` owns the buffer until it is recycled, which ends access
        # even if the backing ring remains mapped.
        var ptr = self._buf_ptr.unsafe_mut_cast[o.mut]().unsafe_origin_cast[o]()
        return Span(unsafe_ptr=ptr, length=len(self))

    @inline(.always)
    def into_index(deinit self) -> UInt16:
        return self.index
