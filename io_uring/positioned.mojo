"""Synchronous exact reads on a borrowed file, independent of its cursor."""

from std.io.file import FileHandle
from std.io.file_descriptor import RawFileDescriptor

from linux_raw.x86_64.general import __NR_pread64
from linux_raw.x86_64.syscall import syscall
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

    var offset: Int64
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
            if Int64(request.length) > Int64.max - request.offset:
                raise request._error("end offset overflows Int64")
            if request.length > Int.max - total:
                raise request._error("total batch length overflows Int")
            total += request.length
        return total


# Bounds both SQ occupancy and the byte count passed to each kernel operation.
comptime _DEPTH = 32
comptime _CHUNK = 1024 * 1024


def _advance(request: FileRange, result: Int, mut done: Int) raises:
    if result > request.length - done:
        raise request._error("completion exceeds remaining bytes")
    if result > 0:
        done += result
    elif result == 0:
        raise request._error(String(t"unexpected EOF after {done} bytes"))
    elif result != Int(Errno.EINTR.id):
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
            request.offset + Int64(done),
        )
        _advance(request, result, done)


def _submit(ring: IoUring[], pending: UInt32) -> Int64:
    return _io_uring_enter_result(
        ring.fd, pending, 0, IoUringEnterFlags(), NO_ENTER_ARG
    )


def _complete_round[
    submit: def(IoUring[], UInt32) thin -> Int64 = _submit
](mut ring: IoUring[], queued: Int, mut results: List[Int]) raises:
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
                results[Int(id)] = Int(rc)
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
            results[Int(cqe.user_data)] = Int(cqe.res)
            outstanding -= 1

    if wait_error:
        raise Error(t"io_uring completion wait: errno {-wait_error}")


def _ring_exact(
    mut ring: IoUring[],
    fd: Fd[_],
    requests: Span[FileRange, _],
    mut buffers: List[List[UInt8]],
) raises:
    for start in range(0, len(requests), _DEPTH):
        var count = min(_DEPTH, len(requests) - start)
        var done = List[Int](length=count, fill=0)
        var results = List[Int](length=count, fill=0)
        while True:
            var sq = ring.sq()
            var queued = 0
            for i in range(count):
                var request = requests[start + i]
                var remaining = request.length - done[i]
                if remaining:
                    var ptr = (
                        buffers[start + i].unsafe_ptr().unsafe_offset(done[i])
                    )
                    _ = (
                        Read(
                            sq.__next__(),
                            fd,
                            ptr.unsafe_bitcast[Int8](),
                            UInt(min(_CHUNK, remaining)),
                        )
                        .offset(UInt64(request.offset) + UInt64(done[i]))
                        .user_data(UInt64(i))
                    )
                    queued += 1
            if queued == 0:
                break
            _complete_round(ring, queued, results)
            # All addresses are retired, even if _advance raises on the first CQE.
            for i in range(count):
                var request = requests[start + i]
                if done[i] < request.length:
                    _advance(request, results[i], done[i])


def _pread_many(
    fd: Fd[_], requests: Span[FileRange, _], dst: MutSpan[UInt8, _]
) raises:
    var cursor = 0
    for request in requests:
        if request.length:
            _pread_exact(fd, request, dst.unsafe_ptr().unsafe_offset(cursor))
        cursor += request.length


struct _Batch(Movable):
    """Reusable per-request state. No destination survives a call."""

    var _done: List[Int]
    var _results: List[Int]
    var _starts: List[Int]

    def __init__(out self, depth: Int):
        self._done = List[Int](length=depth, fill=0)
        self._results = List[Int](length=depth, fill=0)
        self._starts = List[Int](length=depth, fill=0)

    def read(
        mut self,
        mut ring: IoUring[],
        fd: Fd[_],
        requests: Span[FileRange, _],
        dst: MutSpan[UInt8, _],
    ) raises:
        # The caller validated the complete layout before borrowing dst.
        debug_assert(FileRange.total_bytes(requests) == len(dst))
        var depth = len(self._done)
        var cursor = 0
        var base = dst.unsafe_ptr().unsafe_bitcast[Int8]()
        for start in range(0, len(requests), depth):
            var count = min(depth, len(requests) - start)
            for i in range(count):
                self._done[i] = 0
                self._starts[i] = cursor
                cursor += requests[start + i].length
            while True:
                var sq = ring.sq()
                var queued = 0
                for i in range(count):
                    var request = requests[start + i]
                    var done = self._done[i]
                    if done == request.length:
                        continue
                    # SAFETY: validated prefix sums partition the stable
                    # destination. A failed round drains all submitted reads.
                    var dest = base.unsafe_offset(self._starts[i] + done)
                    _ = (
                        Read(
                            sq.__next__(),
                            fd,
                            dest,
                            UInt(min(_CHUNK, request.length - done)),
                        )
                        .offset(UInt64(request.offset) + UInt64(done))
                        .user_data(UInt64(i))
                    )
                    queued += 1
                if not queued:
                    break
                _complete_round(ring, queued, self._results)
                for i in range(count):
                    var request = requests[start + i]
                    if self._done[i] < request.length:
                        _advance(request, self._results[i], self._done[i])


struct PositionedReader(Movable):
    """Reusable exact reader. Ring setup failure selects synchronous pread."""

    var _ring: Optional[IoUring[]]
    var _batch: Optional[_Batch]

    def __init__(out self, *, require_ring: Bool = False) raises:
        self._batch = None
        try:
            self._ring = IoUring[](sq_entries=_DEPTH)
        except err:
            if require_ring:
                raise Error(t"io_uring setup failed: {err}")
            self._ring = None

    @staticmethod
    def synchronous() -> Self:
        """Use pread explicitly, including on a host that permits io_uring."""
        return Self(_ring=None)

    def __init__(out self, *, _ring: NoneType):
        self._ring = None
        self._batch = None

    def method(self) -> StaticString:
        """Return the backend selected when this reader was opened."""
        return "uring" if self._ring else "pread"

    def read_into_at(
        mut self, file: FileHandle, offset: Int64, dst: MutSpan[UInt8, _]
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
        if not len(dst):
            return
        var fd = Fd[origin_of(file)](unsafe_fd=RawFileDescriptor(file)._raw())
        guard case .some(ref ring) = self._ring else:
            _pread_many(fd, requests, dst)
            return
        if not self._batch:
            self._batch = _Batch(_DEPTH)
        self._batch.value().read(ring, fd, requests, dst)

    def read_exact_at(
        mut self, file: FileHandle, offset: Int64, length: Int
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
        var fd = Fd[origin_of(file)](unsafe_fd=RawFileDescriptor(file)._raw())
        if case .some(ref ring) = self._ring:
            _ring_exact(ring, fd, requests, buffers)
        else:
            for i in range(len(requests)):
                _pread_exact(fd, requests[i], buffers[i].unsafe_ptr())
        return buffers^
