from mojix.errno import Errno
from mojix.io_uring import IoUringParams, IoUringSetupFlags
from std.bit import next_power_of_two

comptime SQ_ENTRIES_MAX = 32768
comptime CQ_ENTRIES_MAX = SQ_ENTRIES_MAX * 2


struct Params(Defaultable, ImplicitlyCopyable, Movable):
    var flags: IoUringSetupFlags
    var _cq_entries: UInt32
    var sq_thread_cpu: UInt32
    var sq_thread_idle: UInt32
    var wq_fd: UInt32
    var _dontfork: Bool

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    def __init__(out self):
        self.flags = IoUringSetupFlags()
        self._cq_entries = 0
        self.sq_thread_cpu = 0
        self.sq_thread_idle = 0
        self.wq_fd = 0
        self._dontfork = False

    # ===-------------------------------------------------------------------===#
    # Methods
    # ===-------------------------------------------------------------------===#

    # TODO: Use NonZeroUInt32 value type.
    def cq_entries(mut self, value: UInt32) -> ref[origin_of(self)] Self:
        self._cq_entries = value
        self.flags |= IoUringSetupFlags.CQSIZE
        return self

    def clamp(mut self) -> ref[origin_of(self)] Self:
        self.flags |= IoUringSetupFlags.CLAMP
        return self

    def dontfork(mut self) -> ref[origin_of(self)] Self:
        self._dontfork = True
        return self

    def is_dontfork(self) -> Bool:
        return self._dontfork


struct Entries(TrivialRegisterPassable):
    var sq_entries: UInt32
    var cq_entries: UInt32

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    def __init__(
        out self, *, sq_entries: UInt32, params: IoUringParams
    ) raises Errno:
        var clamp = params.flags.contains(IoUringSetupFlags.CLAMP)
        self.sq_entries = Self._round(sq_entries, SQ_ENTRIES_MAX, clamp)
        if params.flags & IoUringSetupFlags.CQSIZE:
            self.cq_entries = Self._round(
                params.cq_entries, CQ_ENTRIES_MAX, clamp
            )
            if self.cq_entries < self.sq_entries:
                raise Errno.EINVAL
        else:
            self.cq_entries = self.sq_entries * 2

    @staticmethod
    def _round(
        entries: UInt32, limit: UInt32, clamp: Bool
    ) raises Errno -> UInt32:
        """Round up to a power of two, as the kernel does.

        The limit is a power of two, so checking it first gives the same result
        and keeps the rounding from overflowing.
        """
        match entries:
            case 0:
                raise Errno.EINVAL
            case count if count <= limit:
                return next_power_of_two(count)
            case _:
                guard clamp else:
                    raise Errno.EINVAL
                return limit
