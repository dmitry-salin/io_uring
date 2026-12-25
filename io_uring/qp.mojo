from .buf import BufRing
from .cq import Cq, CqPtr
from .sq import Sq, SqPtr
from .modes import PollingMode, NOPOLL, IOPOLL, SQPOLL
from .mm import MemoryMapping, Region
from .params import Params
from mojix.ctypes import c_void
from mojix.errno import Errno
from mojix.fd import OwnedFd
from mojix.io_uring import (
    Sqe,
    SQE,
    SQE64,
    Cqe,
    CQE,
    CQE16,
    IoUringParams,
    IoUringSetupFlags,
    IoUringFeatureFlags,
    IoUringSqFlags,
    IoUringEnterFlags,
    io_sqring_offsets,
    io_cqring_offsets,
    io_uring_setup,
    io_uring_register,
    io_uring_enter,
    IORING_OFF_SQ_RING,
    IORING_OFF_SQES,
    RegisterArg,
    EnterArg,
    NO_ENTER_ARG,
)
from mojix.utils import DTypeArray
from std.sys.info import size_of
from std.sys.intrinsics import unlikely


struct IoUring[
    sqe: SQE = SQE64,
    cqe: CQE = CQE16,
    polling: PollingMode = NOPOLL,
    *,
    is_registered: Bool = False,
](Movable):
    var _sq: Sq[Self.sqe, Self.polling]
    var _cq: Cq[Self.cqe]
    var fd: OwnedFd[Self.is_registered]
    var mem: MemoryMapping[Self.sqe, Self.cqe]

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    def __init__(out self, *, sq_entries: UInt32) raises:
        self = Self(sq_entries=sq_entries, params=Params())

    def __init__(out self, *, sq_entries: UInt32, params: Params) raises:
        var io_uring_params = IoUringParams()
        io_uring_params.cq_entries = params._cq_entries
        io_uring_params.flags = params.flags
        io_uring_params.sq_thread_cpu = params.sq_thread_cpu
        io_uring_params.sq_thread_idle = params.sq_thread_idle
        io_uring_params.wq_fd = params.wq_fd
        self = Self(sq_entries=sq_entries, params=io_uring_params)
        if params.is_dontfork():
            self.mem.dontfork()

    def __init__(
        out self, *, sq_entries: UInt32, mut params: IoUringParams
    ) raises:
        params.flags = Self._resolve_setup_flags(params.flags)

        comptime if Self.is_registered:
            self.mem = MemoryMapping[Self.sqe, Self.cqe](sq_entries, params)
            self.fd = io_uring_setup[Self.is_registered](sq_entries, params)
        else:
            var fd = io_uring_setup[Self.is_registered](sq_entries, params)
            if not params.features & IoUringFeatureFlags.SINGLE_MMAP:
                raise "system outdated"
            var ring_len = params.cq_off.cqes + params.cq_entries * UInt32(
                Self.cqe.size
            )
            if not params.flags & IoUringSetupFlags.NO_SQARRAY:
                var sq_len = params.sq_off.array + params.sq_entries * UInt32(
                    size_of[UInt32]()
                )
                ring_len = max(ring_len, sq_len)
            var sq_cq_mem = Region(
                fd=fd,
                offset=IORING_OFF_SQ_RING,
                len=UInt(ring_len),
            )
            var sqes_mem = Region(
                fd=fd,
                offset=IORING_OFF_SQES,
                len=UInt(params.sq_entries * UInt32(Self.sqe.size)),
            )
            self.fd = fd^
            self.mem = MemoryMapping[Self.sqe, Self.cqe](
                sqes_mem=sqes_mem^, sq_cq_mem=sq_cq_mem^
            )

        self._sq = Sq[Self.sqe, Self.polling](
            params,
            sq_cq_mem=self.mem.sq_cq_mem,
            sqes_mem=self.mem.sqes_mem,
        )
        self._cq = Cq[Self.cqe](params, sq_cq_mem=self.mem.sq_cq_mem)

    def __deinit__(deinit self):
        # Ensure that `MemoryMapping` is released before `self.fd`
        # as it may depend on it.
        self.mem^.__deinit__()
        self.fd^.__deinit__()

    @inline(.always)
    def __init__(out self, *, deinit move: Self):
        """Moves data of an existing IoUring into a new one.

        Args:
            move: The existing IoUring.
        """
        self._sq = move._sq^
        self._cq = move._cq^
        self.fd = move.fd^
        self.mem = move.mem^

    # ===-------------------------------------------------------------------===#
    # Methods
    # ===-------------------------------------------------------------------===#

    @staticmethod
    def _resolve_setup_flags(
        flags: IoUringSetupFlags,
    ) raises -> IoUringSetupFlags:
        comptime assert (
            Self.polling is not SQPOLL
        ), "SQPOLL mode is disabled because Mojo does not have atomic fence"

        comptime required = (
            Self.sqe.setup_flags
            | Self.cqe.setup_flags
            | Self.polling.setup_flags
            | OwnedFd[Self.is_registered].SETUP_FLAGS
        )
        # These bits change assumptions made by the queue or memory setup.
        # The queues use fixed entry sizes and track the SQ head and tail.
        comptime constrained_flags = (
            IoUringSetupFlags.SQE128
            | IoUringSetupFlags.CQE32
            | IoUringSetupFlags.SQE_MIXED
            | IoUringSetupFlags.CQE_MIXED
            | IoUringSetupFlags.SQ_REWIND
            | IoUringSetupFlags.IOPOLL
            | IoUringSetupFlags.HYBRID_IOPOLL
            | IoUringSetupFlags.SQPOLL
            | IoUringSetupFlags.SQ_AFF
            | IoUringSetupFlags.NO_MMAP
            | IoUringSetupFlags.REGISTERED_FD_ONLY
        )
        comptime allowed = (
            required | IoUringSetupFlags.HYBRID_IOPOLL if Self.polling
            is IOPOLL else required
        )
        var conflicts = (
            flags.bits() & constrained_flags.bits() & ~allowed.bits()
        )
        if conflicts:
            raise Error(
                t"setup flags incompatible with typed ring (mask {conflicts})"
            )
        return flags | required

    @inline(.always)
    def sq(
        mut self,
    ) -> SqPtr[Self.sqe, Self.polling, origin_of(self._sq)]:
        """Returns the submission queue after refreshing its kernel head."""
        self.sync_sq_head()
        return self.unsynced_sq()

    @inline(.always)
    def unsynced_sq(
        mut self,
    ) -> SqPtr[Self.sqe, Self.polling, origin_of(self._sq)]:
        """Returns the submission queue using its last observed kernel head."""
        return self._sq

    @inline(.always)
    def sync_sq_head(mut self):
        self._sq.sync_head()

    @inline(.always)
    def submit_and_wait(mut self, *, wait_nr: UInt32) raises Errno -> UInt32:
        return self.submit_and_wait(wait_nr=wait_nr, arg=NO_ENTER_ARG)

    @inline(.always)
    def submit_and_wait(
        mut self, *, wait_nr: UInt32, arg: EnterArg
    ) raises Errno -> UInt32:
        var submitted = self._sq.flush()
        var flags = IoUringEnterFlags()

        var cq_needs_enter = wait_nr > 0 or self.cq_needs_enter()

        if self.sq_needs_enter(submitted, flags) or cq_needs_enter:
            if cq_needs_enter:
                flags |= IoUringEnterFlags.GETEVENTS
            var consumed = self.enter(
                to_submit=submitted, min_complete=wait_nr, flags=flags, arg=arg
            )
            self.sync_sq_head()
            return consumed

        return submitted

    @inline(.always)
    def sq_needs_enter(
        self, submitted: UInt32, mut flags: IoUringEnterFlags
    ) -> Bool:
        comptime if Self.polling is not SQPOLL:
            return True

        if submitted == 0:
            return False

        # FIXME: Need to use atomic fence here to ensure the kernel
        # can see the store to the `self._sq._tail` before we read the flags.
        # [Reference]: https://github.com/modularml/mojo/issues/3162.

        if unlikely(Bool(self._sq.flags() & IoUringSqFlags.NEED_WAKEUP)):
            flags |= IoUringEnterFlags.SQ_WAKEUP
            return True

        return False

    @inline(.always)
    def cq(
        mut self, *, wait_nr: UInt32
    ) raises Errno -> CqPtr[Self.cqe, origin_of(self._cq)]:
        return self.cq(wait_nr=wait_nr, arg=NO_ENTER_ARG)

    @inline(.always)
    def cq(
        mut self, *, wait_nr: UInt32, arg: EnterArg
    ) raises Errno -> CqPtr[Self.cqe, origin_of(self._cq)]:
        self.flush_cq(wait_nr, arg)
        return self._cq

    @inline(.always)
    def flush_cq(mut self, wait_nr: UInt32, arg: EnterArg) raises Errno:
        self._cq.sync_tail()
        var ready = len(self._cq)
        if ready < Int(wait_nr) or (ready == 0 and self.cq_needs_flush()):
            _ = self.enter(
                to_submit=0,
                min_complete=wait_nr,
                flags=IoUringEnterFlags.GETEVENTS,
                arg=arg,
            )
            self._cq.sync_tail()

    @inline(.always)
    def cq_needs_flush(self) -> Bool:
        return Bool(
            self._sq.flags()
            & (IoUringSqFlags.CQ_OVERFLOW | IoUringSqFlags.TASKRUN)
        )

    @inline(.always)
    def cq_needs_enter(self) -> Bool:
        comptime if Self.polling is IOPOLL:
            return True
        else:
            return self.cq_needs_flush()

    @inline(.always)
    def register(self, arg: RegisterArg) raises Errno -> UInt32:
        return io_uring_register(self.fd, arg)

    @inline(.always)
    def enter(
        self,
        *,
        to_submit: UInt32,
        min_complete: UInt32,
        flags: IoUringEnterFlags,
        arg: EnterArg,
    ) raises Errno -> UInt32:
        return io_uring_enter(
            self.fd,
            to_submit=to_submit,
            min_complete=min_complete,
            flags=flags,
            arg=arg,
        )

    @inline(.always)
    def create_buf_ring(
        self,
        *,
        bgid: UInt16,
        entries: UInt16,
        entry_size: UInt32,
        out ring: BufRing[Self.is_registered, origin_of(self.fd)],
    ) raises Errno:
        """Register a group of buffers, which the result owns."""
        ring = BufRing(
            self.fd, bgid=bgid, entries=entries, entry_size=entry_size
        )
