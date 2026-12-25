"""Synchronous exact reads on a borrowed file, independent of its cursor."""

from std.io.file import FileHandle

from linux_raw.general import __NR_pread64
from linux_raw.syscall import syscall
from mojix.ctypes import c_void
from mojix.errno import Errno
from mojix.fd import Fd
from mojix.io_uring import (
    NO_ENTER_ARG,
    IoUringEnterFlags,
    _io_uring_enter_result,
)
from .cq import CqPtr
from .op import Read
from .qp import IoUring


@fieldwise_init
struct FileRange(TrivialRegisterPassable):
    """A byte offset from the start of a file and a byte count."""

    var offset: Int
    var length: Int

    def _error(self, reason: String) -> Error:
        return Error(
            t"read at offset {self.offset}, length {self.length}: {reason}"
        )

    @staticmethod
    def total_bytes(requests: Span[FileRange, _]) raises -> Int:
        """Validate every file range and return their checked length sum."""
        var total = 0
        for request in requests:
            if request.offset < 0 or request.length < 0:
                raise request._error("negative offset or length")
            if request.length > Int.max - request.offset:
                raise request._error("end offset overflows Int")
            if request.length > Int.max - total:
                raise request._error("total batch length overflows Int")
            total += request.length
        return total


# Bounds both SQ occupancy and the byte count passed to each kernel operation.
comptime _DEPTH = 32
comptime _CHUNK = 1024 * 1024


comptime _INTERRUPTED = Int(Errno.EINTR.id)


def _advance(request: FileRange, result: Int, mut done: Int) raises:
    match result:
        case count if count > request.length - done:
            raise request._error("completion exceeds remaining bytes")
        case count if count > 0:
            done += count
        case 0:
            raise request._error(String(t"unexpected EOF after {done} bytes"))
        case == _INTERRUPTED:
            pass
        case _:
            raise request._error(String(t"errno {-result}"))


def _pread_exact(
    fd: Fd[_], request: FileRange, dst: MutPointer[UInt8, _]
) raises:
    var done = 0
    while done < request.length:
        var result = syscall[__NR_pread64, Int](
            fd.unsafe_fd(),
            dst.unsafe_offset(done),
            min(request.length - done, _CHUNK),
            Int64(request.offset + done),
        )
        _advance(request, result, done)


comptime _Address = MutPointer[c_void, MutUntrackedOrigin]


struct _Slot(Copyable, Defaultable):
    """One piece of a range, and the result of its last read."""

    var busy: Bool
    """Whether the slot holds an unfinished piece. If not, ignore the rest."""
    var request: Int
    """Index of the range."""
    var done: Int
    """Position within the range of the next byte to read."""
    var end: Int
    """Position within the range where the piece ends."""
    var dest: _Address
    """Destination of the range's first byte."""
    var result: Int
    """Byte count or negated errno."""

    def __init__(out self):
        self.busy = False
        self.request = 0
        self.done = 0
        self.end = 0
        self.dest = _Address.unsafe_dangling()
        self.result = 0

    def precedes(self, other: Self) -> Bool:
        """Compare positions in request order. Both slots must be busy."""
        if self.request != other.request:
            return self.request < other.request
        return self.done < other.done


def _submit(ring: IoUring[], pending: UInt32) -> Int64:
    return _io_uring_enter_result(
        ring.fd, pending, 0, IoUringEnterFlags(), NO_ENTER_ARG
    )


def _complete_round[
    submit: def(IoUring[], UInt32) thin -> Int64 = _submit
](mut ring: IoUring[], queued: Int, slots: MutSpan[_Slot, _]) raises:
    """Submit the queued entries and wait for all of them.

    Each entry's user_data is the index of the slot that takes its result.
    """
    # This ring has one submitter and no SQPOLL. After enter returns the
    # kernel head is authoritative, including after a partial submission.
    var pending = ring._sq.flush()
    var wait_error: Int64 = 0
    while pending:
        var requested = pending
        var rc = submit(ring, requested)
        pending = ring._sq.flush()
        if rc == 0 and pending == requested:
            # No SQPOLL worker can advance this queue independently. Avoid
            # retrying the same suffix forever on a zero-progress return.
            rc = Int64(Errno.EIO.id)
        if rc < 0 and rc != Int64(Errno.EINTR.id):
            # Only this thread can consume the published SQEs. Retract the
            # unconsumed suffix and record the error for each of its requests.
            for slot in range(Int(pending)):
                var index = (
                    ring._sq.sqe_head + UInt32(slot)
                ) & ring._sq.ring_mask
                var id = ring._sq.sqes[unsafe_offset=index].user_data
                slots[Int(id)].result = Int(rc)
            ring._sq.sqe_tail = ring._sq.sqe_head
            ring._sq.sync_tail()
            break

    var outstanding = queued - Int(pending)
    while outstanding:
        ring._cq.sync_tail()
        if not ring._cq:
            var rc = _io_uring_enter_result(
                ring.fd, 0, 1, .GETEVENTS, NO_ENTER_ARG
            )
            if rc < 0 and rc != Int64(Errno.EINTR.id) and not wait_error:
                wait_error = rc
            continue
        for cqe in CqPtr(ring._cq):
            slots[Int(cqe.user_data)].result = Int(cqe.res)
            outstanding -= 1

    if wait_error:
        raise Error(t"io_uring completion wait: errno {-wait_error}")


def _pread_many(
    fd: Fd[_], requests: Span[FileRange, _], dst: MutSpan[UInt8, _]
) raises:
    var cursor = 0
    for request in requests:
        if request.length:
            _pread_exact(fd, request, dst.unsafe_ptr().unsafe_offset(cursor))
        cursor += request.length


struct _Batch[depth: Int](Movable):
    """Reusable queue slots. No destination survives a call.

    Each slot reads one piece of at most _CHUNK bytes. A long range spreads
    over many slots, and a finished slot takes the next piece in request order.

    Parameters:
        depth: The number of slots, at most the ring's submission entries.
    """

    var _slots: Array[_Slot, Self.depth]

    def __init__(out self):
        self._slots = Array[_Slot, Self.depth](fill=_Slot())

    def read[
        Dest: def(Int, Int) -> _Address
    ](
        mut self,
        mut ring: IoUring[],
        fd: Fd[_],
        requests: Span[FileRange, _],
        dest: Dest,
    ) raises:
        """Read every range. The caller has validated them.

        dest maps a range's index, and the summed length of the ranges before
        it, to storage that holds the whole range and outlives this call.
        """
        # A call that raised can leave slots busy.
        for ref slot in self._slots:
            slot.busy = False
        var next = 0
        var start = 0
        var before = 0
        while True:
            var sq = ring.sq()
            var queued = 0
            for i in range(Self.depth):
                ref slot = self._slots[i]
                if not slot.busy:
                    while (
                        next < len(requests) and start == requests[next].length
                    ):
                        before += start
                        start = 0
                        next += 1
                    if next == len(requests):
                        continue
                    slot.busy = True
                    slot.request = next
                    slot.dest = dest(next, before)
                    slot.done = start
                    start += min(_CHUNK, requests[next].length - start)
                    slot.end = start
                var offset = requests[slot.request].offset + slot.done
                # SAFETY: pieces are disjoint and lie within storage that dest
                # keeps alive. A failed round drains all submitted reads.
                _ = (
                    Read(
                        sq.__next__(),
                        fd,
                        slot.dest.unsafe_offset(slot.done),
                        UInt(slot.end - slot.done),
                    )
                    .offset(UInt64(offset))
                    .user_data(UInt64(i))
                )
                queued += 1
            guard queued else:
                return
            _complete_round(ring, queued, Span(self._slots))
            self._settle(requests)

    def _settle(mut self, requests: Span[FileRange, _]) raises:
        """Record progress and free finished slots. Raise the first failure."""
        var failed: Optional[Int] = None
        for i in range(Self.depth):
            ref slot = self._slots[i]
            guard slot.busy else:
                continue
            match slot.result:
                case count if count > 0:
                    _advance(requests[slot.request], count, slot.done)
                    slot.busy = slot.done < slot.end
                case == _INTERRUPTED:
                    pass
                case _:
                    guard case .some(first) = failed else:
                        failed = i
                        continue
                    if slot.precedes(self._slots[first]):
                        failed = i
        guard case .some(first) = failed else:
            return
        ref slot = self._slots[first]
        if slot.result == 0:
            # An earlier piece of this range is still short, so the file ends
            # there or later. Read on until it reports where.
            for other in self._slots:
                if (
                    other.busy
                    and other.request == slot.request
                    and other.precedes(slot)
                ):
                    return
        _advance(requests[slot.request], slot.result, slot.done)


struct PositionedReader(Movable):
    """Reusable exact reader over a private ring, or pread where requested."""

    var _ring: Optional[IoUring[]]
    var _fallback_reason: Optional[String]
    var _batch: _Batch[_DEPTH]

    def __init__(out self, *, allow_fallback: Bool = False) raises:
        """Set up a ring.

        Args:
            allow_fallback: Use pread if ring setup fails, and record why in
                fallback_reason(). Otherwise that failure raises.
        """
        self._batch = _Batch[_DEPTH]()
        self._fallback_reason = None
        try:
            self._ring = IoUring[](sq_entries=_DEPTH)
        except err:
            guard allow_fallback else:
                raise Error(
                    t"io_uring setup failed: {err}. Pass allow_fallback=True to"
                    t" use pread instead"
                )
            self._ring = None
            self._fallback_reason = String(err)

    @staticmethod
    def synchronous() -> Self:
        """Use pread explicitly, including on a host that permits io_uring."""
        return Self(_ring=None)

    def __init__(out self, *, _ring: NoneType):
        self._ring = None
        self._fallback_reason = None
        self._batch = _Batch[_DEPTH]()

    def fallback_reason(self) -> Optional[String]:
        """Return the setup error if this reader fell back to pread."""
        return self._fallback_reason.copy()

    def method(self) -> StaticString:
        """Return the backend selected when this reader was opened."""
        return "uring" if self._ring else "pread"

    def read_into_at(
        mut self, file: FileHandle, offset: Int, dst: MutSpan[UInt8, _]
    ) raises:
        """Fill the entire destination, leaving the file cursor unchanged."""
        var requests: Array[FileRange, 1] = [FileRange(offset, len(dst))]
        self.read_many_into_at(file, Span(requests), dst)

    def read_many_into_at(
        mut self,
        file: FileHandle,
        requests: Span[FileRange, _],
        dst: MutSpan[UInt8, _],
    ) raises:
        """Concatenate exact reads into an equally sized caller-owned span.

        Validate the whole batch before writing. A file error can leave
        partial bytes in dst. Every submitted read has retired on return,
        even on an error, so the caller may immediately reuse its storage.
        """
        if FileRange.total_bytes(requests) != len(dst):
            raise Error("Destination length differs from total batch length")
        guard len(dst) else:
            return
        var fd = Fd.borrow(file)
        guard case .some(ref ring) = self._ring else:
            _pread_many(fd, requests, dst)
            return
        var base = dst.unsafe_ptr().unsafe_origin_cast[MutUntrackedOrigin]()

        def packed(index: Int, before: Int) {imm base} -> _Address:
            return base.unsafe_offset(before)

        self._batch.read(ring, fd, requests, packed)

    def read_exact_at(
        mut self, file: FileHandle, offset: Int, length: Int
    ) raises -> List[UInt8]:
        """Read length bytes starting at offset without seeking the file."""
        var results = self.read_many_exact_at(file, [FileRange(offset, length)])
        return results.pop()

    def read_many_exact_at(
        mut self, file: FileHandle, requests: List[FileRange]
    ) raises -> List[List[UInt8]]:
        """Accept a list or a list literal, including an empty batch."""
        return self.read_many_exact_at(file, Span(requests))

    def read_many_exact_at(
        mut self, file: FileHandle, requests: Span[FileRange, _]
    ) raises -> List[List[UInt8]]:
        """Read independent ranges into owned buffers in request order."""
        _ = FileRange.total_bytes(requests)

        # Materialize every allocation before writing its address to an SQE.
        def allocate(i: Int) {imm requests} -> List[UInt8]:
            return List[UInt8](length=requests[i].length, fill=0)

        var buffers = List[List[UInt8]](
            length=len(requests), fill_with=allocate
        )
        var fd = Fd.borrow(file)
        if case .some(ref ring) = self._ring:

            def separate(index: Int, before: Int) {imm buffers} -> _Address:
                return (
                    buffers[index]
                    .unsafe_ptr()
                    .unsafe_mut_cast[True]()
                    .unsafe_origin_cast[MutUntrackedOrigin]()
                )

            self._batch.read(ring, fd, requests, separate)
        else:
            for i in range(len(requests)):
                _pread_exact(fd, requests[i], buffers[i].unsafe_ptr())
        return buffers^
