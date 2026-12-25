from .mm import Region
from .op import _nop_data
from .modes import PollingMode, SQPOLL
from .utils import AtomicOrdering, _atomic_load, _atomic_store
from mojix.io_uring import (
    Sqe,
    SQE,
    SQE64,
    SQE128,
    IoUringParams,
    IoUringSetupFlags,
    IoUringSqFlags,
)
from mojix.utils import _size_eq, _align_eq
from std.memory import Pointer


struct Sq[type: SQE, polling: PollingMode](Boolable, Movable, Sized):
    """Submission Queue."""

    var _head: Pointer[UInt32, MutUntrackedOrigin]
    var _tail: Pointer[UInt32, MutUntrackedOrigin]
    var _flags: Pointer[UInt32, MutUntrackedOrigin]
    var dropped: Pointer[UInt32, MutUntrackedOrigin]

    var array: Optional[Pointer[UInt32, MutUntrackedOrigin]]
    var sqes: Pointer[Sqe[Self.type], MutUntrackedOrigin]

    # Last observed kernel head. Only consumed entries may be reused.
    var sqe_head: UInt32
    var sqe_tail: UInt32

    var ring_mask: UInt32
    var ring_entries: UInt32

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    def __init__(
        out self,
        params: IoUringParams,
        *,
        sq_cq_mem: Region,
        sqes_mem: Region,
    ) raises:
        comptime assert (
            Self.type is SQE64 or Self.type is SQE128
        ), "SQE must be equal to SQE64 or SQE128"
        _size_eq[Sqe[Self.type], Self.type.size]()
        _align_eq[Sqe[Self.type], Self.type.align]()

        self._head = sq_cq_mem.unsafe_ptr[UInt32](
            offset=params.sq_off.head, count=1
        )
        self._tail = sq_cq_mem.unsafe_ptr[UInt32](
            offset=params.sq_off.tail, count=1
        )
        self._flags = sq_cq_mem.unsafe_ptr[UInt32](
            offset=params.sq_off.flags, count=1
        )
        self.dropped = sq_cq_mem.unsafe_ptr[UInt32](
            offset=params.sq_off.dropped, count=1
        )
        self.ring_mask = sq_cq_mem.unsafe_ptr[UInt32](
            offset=params.sq_off.ring_mask, count=1
        )[]
        self.ring_entries = sq_cq_mem.unsafe_ptr[UInt32](
            offset=params.sq_off.ring_entries, count=1
        )[]
        # We expect the kernel copies `params.sq_entries` to the UInt32
        # pointed to by `params.sq_off.ring_entries`.
        # [Linux]: https://github.com/torvalds/linux/blob/v6.7/io_uring/io_uring.c#L38.
        if self.ring_entries != params.sq_entries or self.ring_entries == 0:
            raise "invalid sq ring_entries value"
        if self.ring_mask != self.ring_entries - 1:
            raise "invalid sq ring_mask value"

        if params.flags & IoUringSetupFlags.NO_SQARRAY:
            self.array = None
        else:
            var array = sq_cq_mem.unsafe_ptr[UInt32](
                offset=params.sq_off.array, count=self.ring_entries
            )
            # Directly map `sq` slots to `sqes`.
            for i in range(self.ring_entries):
                _atomic_store(array.unsafe_offset(i), UInt32(i))
            self.array = array

        self.sqes = sqes_mem.unsafe_ptr[Sqe[Self.type]](
            offset=0, count=self.ring_entries
        )
        self.sqe_head = self._head[]
        self.sqe_tail = self._tail[]

    @inline(.always)
    def __init__(out self, *, deinit move: Self):
        """Moves data of an existing Sq into a new one.

        Args:
            move: The existing Sq.
        """
        self._head = move._head
        self._tail = move._tail
        self._flags = move._flags
        self.dropped = move.dropped
        self.array = move.array
        self.sqes = move.sqes
        self.sqe_head = move.sqe_head
        self.sqe_tail = move.sqe_tail
        self.ring_mask = move.ring_mask
        self.ring_entries = move.ring_entries

    # ===-------------------------------------------------------------------===#
    # Trait implementations
    # ===-------------------------------------------------------------------===#

    @inline(.always)
    def __len__(self) -> Int:
        """Returns the number of available sq entries.

        Returns:
            The number of available sq entries.
        """
        return Int(self.ring_entries - (self.sqe_tail - self.sqe_head))

    @inline(.always)
    def __bool__(self) -> Bool:
        """Checks whether the sq has any available entries or not.

        Returns:
            `False` if the sq is full, `True` if there is at least one available
            entry.
        """
        return self.sqe_tail - self.sqe_head != self.ring_entries

    # ===-------------------------------------------------------------------===#
    # Methods
    # ===-------------------------------------------------------------------===#

    @inline(.always)
    def sync_head(mut self):
        self.sqe_head = self.head[AtomicOrdering.acquire]()

    @inline(.always)
    def head[ordering: AtomicOrdering](self) -> UInt32:
        comptime if Self.polling is SQPOLL:
            return _atomic_load[ordering](self._head)
        else:
            return self._head[]

    @inline(.always)
    def sync_tail(mut self):
        _atomic_store(self._tail, self.sqe_tail)

    @inline(.always)
    def flush(mut self) -> UInt32:
        # Only userspace writes the shared tail. The release store publishes
        # the SQE writes before the kernel sees the new tail.
        if self._tail[] != self.sqe_tail:
            self.sync_tail()

        # Include entries still pending from a previous submission.
        self.sync_head()
        return self.sqe_tail - self.sqe_head

    @inline(.always)
    def flags(self) -> IoUringSqFlags:
        return IoUringSqFlags(
            bits=_atomic_load[AtomicOrdering.relaxed](self._flags)
        )


struct SqPtr[type: SQE, polling: PollingMode, sq_origin: MutOrigin](
    Boolable, RegisterPassable, Sized
):
    var sq: Pointer[Sq[Self.type, Self.polling], Self.sq_origin]

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    @implicit
    @inline(.always)
    def __init__(out self, ref[Self.sq_origin] sq: Sq[Self.type, Self.polling]):
        self.sq = Pointer(to=sq)

    # ===------------------------------------------------------------------=== #
    # Operator dunders
    # ===------------------------------------------------------------------=== #

    @inline(.always)
    def __iter__(var self) -> Self:
        return self^

    @inline(.always)
    def __next__[
        origin: MutOrigin
    ](ref[origin] self) raises StopIteration -> ref[origin] Sqe[Self.type]:
        if not self:
            raise StopIteration()
        var ptr = self.sq[].sqes.unsafe_offset(
            self.sq[].sqe_tail & self.sq[].ring_mask
        )
        self.sq[].sqe_tail += 1
        var mut_ptr = rebind[Pointer[Sqe[Self.type], origin]](ptr)
        return _nop_data(mut_ptr[])

    # ===------------------------------------------------------------------=== #
    # Trait implementations
    # ===------------------------------------------------------------------=== #

    @inline(.always)
    def __len__(self) -> Int:
        """Returns the number of available sq entries.

        Returns:
            The number of available sq entries.
        """
        return len(self.sq[])

    @inline(.always)
    def __bool__(self) -> Bool:
        """Checks whether the sq has any available entries or not.

        Returns:
            `False` if the sq is full, `True` if there is at least one available
            entry.
        """
        return Bool(self.sq[])
