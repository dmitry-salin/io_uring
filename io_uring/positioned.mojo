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


# Bounds both SQ occupancy and the byte count passed to each kernel operation.
comptime _DEPTH = 32
comptime _CHUNK = 1024 * 1024


def _advance(request: FileRange, result: Int, mut done: Int) raises:
    if result > 0:
        done += result
    elif result == 0:
        raise request._error(String(t"unexpected EOF after {done} bytes"))
    elif result != Int(Errno.EINTR.id):
        raise request._error(String(t"errno {-result}"))


def _pread_exact(fd: Fd[_], request: FileRange, mut buffer: List[UInt8]) raises:
    var done = 0
    while done < request.length:
        var result = syscall[__NR_pread64, Int](
            fd.unsafe_fd(),
            buffer.unsafe_ptr().unsafe_offset(done),
            min(request.length - done, _CHUNK),
            request.offset + Int64(done),
        )
        _advance(request, result, done)


def _complete_round(
    mut ring: IoUring[], queued: Int, mut results: List[Int]
) raises:
    # This ring has one submitter and no SQPOLL. After enter returns the
    # kernel head is authoritative, including after a partial submission.
    var pending = ring._sq.flush()
    var wait_error: Int64 = 0
    while pending:
        var rc = _io_uring_enter_result(
            ring.fd, pending, 0, IoUringEnterFlags(), NO_ENTER_ARG
        )
        pending = ring._sq.flush()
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
            if rc < 0 and rc != Int64(Errno.EINTR.id):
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


struct PositionedReader(Movable):
    """Reusable exact reader. Ring setup failure selects synchronous pread."""

    var _ring: Optional[IoUring[]]

    def __init__(out self, *, require_ring: Bool = False) raises:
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
        var total = 0
        for request in requests:
            if request.offset < 0 or request.length < 0:
                raise request._error("negative offset or length")
            if Int64(request.length) > Int64.max - request.offset:
                raise request._error("end offset overflows Int64")
            if request.length > Int.max - total:
                raise request._error("total batch length overflows Int")
            total += request.length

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
                _pread_exact(fd, requests[i], buffers[i])
        return buffers^
