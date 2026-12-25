from .close import close
from .ctypes import c_int
from .io_uring import (
    io_uring_register,
    IoUringSetupFlags,
    IoUringRegisterOp,
    IoUringRegisterFlags,
    IoUringEnterFlags,
    IoUringSqeFlags,
    IoUringRsrcUpdate,
)
from std.io import FileHandle, RawFileDescriptor


comptime UnsafeFd = c_int
"""An unsafe file descriptor.
 It represents identifiers that can be passed to low-level OS APIs.
 """
comptime NoFd = -1
"""Can be used to pass an unsafe file descriptor argument to syscalls
like `mmap`, where it indicates that the argument is omitted.
"""


trait FromUnsafeFileDescriptor:
    def __init__(out self, *, unsafe_fd: UnsafeFd):
        ...


trait UnsafeFileDescriptor:
    """A trait to extract the unsafe file descriptor from an underlying object.
    """

    def unsafe_fd(self) -> UnsafeFd:
        """Extracts the unsafe file descriptor.

        This function is typically used to "borrow" an owned file descriptor.
        When used in this way, this method does not pass ownership of the
        file descriptor to the caller, and the file descriptor is only
        guaranteed to be valid while the original object has not yet been
        destroyed.

        Returns:
            The unsafe file descriptor.
        """
        ...


trait FileDescriptor(FromUnsafeFileDescriptor, Movable, UnsafeFileDescriptor):
    def fd[o: ImmOrigin, //](ref[o] self) -> Fd[o]:
        ...


trait IoUringFileDescriptor(
    FromUnsafeFileDescriptor, Movable, UnsafeFileDescriptor
):
    comptime IS_REGISTERED: Bool
    comptime SETUP_FLAGS: IoUringSetupFlags
    comptime REGISTER_FLAGS: IoUringRegisterFlags
    comptime ENTER_FLAGS: IoUringEnterFlags
    comptime SQE_FLAGS: IoUringSqeFlags

    def io_uring_fd(self) -> IoUringFd[Self.IS_REGISTERED]:
        ...


struct Fd[origin: ImmOrigin = ImmUntrackedOrigin](
    FileDescriptor,
    IoUringFileDescriptor,
    TrivialRegisterPassable,
):
    comptime IS_REGISTERED = False
    comptime SETUP_FLAGS = IoUringSetupFlags()
    comptime REGISTER_FLAGS = IoUringRegisterFlags()
    comptime ENTER_FLAGS = IoUringEnterFlags()
    comptime SQE_FLAGS = IoUringSqeFlags()

    var _fd: UnsafeFd

    @inline(.nodebug)
    def __init__(out self, *, unsafe_fd: UnsafeFd):
        """Constructs an Fd from an unsafe file descriptor.

        Args:
            unsafe_fd: The unsafe file descriptor.

        Safety:
            The resource pointed to by `unsafe_fd` must be open.
        """

        self._fd = unsafe_fd

    @inline(.nodebug)
    @staticmethod
    def borrow[o: ImmOrigin, //](ref[o] file: FileHandle) -> Fd[o]:
        """Borrows the descriptor of an open file.

        The compiler rejects using the result after `file` is moved. It can't
        see an operation in flight, so keep the file open until it completes.

        Args:
            file: The open file.

        Returns:
            A descriptor that is valid while `file` is.
        """
        return Fd[o](unsafe_fd=RawFileDescriptor(file)._raw())

    # ===------------------------------------------------------------------=== #
    # Trait implementations
    # ===------------------------------------------------------------------=== #

    @inline(.nodebug)
    def unsafe_fd(self) -> UnsafeFd:
        """Extracts an unsafe file descriptor.

        Returns:
            The unsafe file descriptor.
        """
        return self._fd

    @inline(.nodebug)
    def fd[o: ImmOrigin, //](ref[o] self) -> Fd[o]:
        return Fd[o](unsafe_fd=self._fd)

    @inline(.nodebug)
    def io_uring_fd(self) -> IoUringFd[Self.IS_REGISTERED]:
        return IoUringFd[Self.IS_REGISTERED](unsafe_fd=self._fd)


struct IoUringFd[is_registered: Bool](
    FileDescriptor, IoUringFileDescriptor, TrivialRegisterPassable
):
    comptime IS_REGISTERED = Self.is_registered

    comptime SETUP_FLAGS = IoUringSetupFlags.REGISTERED_FD_ONLY | IoUringSetupFlags.NO_MMAP if Self.is_registered else IoUringSetupFlags()

    comptime REGISTER_FLAGS = IoUringRegisterFlags.REGISTER_USE_REGISTERED_RING if Self.is_registered else IoUringRegisterFlags()

    comptime ENTER_FLAGS = IoUringEnterFlags.REGISTERED_RING if Self.is_registered else IoUringEnterFlags()

    comptime SQE_FLAGS = IoUringSqeFlags.FIXED_FILE if Self.is_registered else IoUringSqeFlags()

    var _fd: UnsafeFd

    @inline(.nodebug)
    def __init__(out self, *, unsafe_fd: UnsafeFd):
        """Constructs an IoUringFd from an unsafe file descriptor.

        Args:
            unsafe_fd: The unsafe file descriptor.

        Safety:
            The resource pointed to by `unsafe_fd` must be open.
        """

        self._fd = unsafe_fd

    # ===------------------------------------------------------------------=== #
    # Trait implementations
    # ===------------------------------------------------------------------=== #

    @inline(.nodebug)
    def unsafe_fd(self) -> UnsafeFd:
        """Extracts an unsafe file descriptor.

        Returns:
            The unsafe file descriptor.
        """
        return self._fd

    @inline(.nodebug)
    def fd[o: ImmOrigin, //](ref[o] self) -> Fd[o]:
        comptime assert not Self.is_registered
        return Fd[o](unsafe_fd=self._fd)

    @inline(.nodebug)
    def io_uring_fd(self) -> IoUringFd[Self.is_registered]:
        return self


struct OwnedFd[is_registered: Bool = False](
    FileDescriptor, IoUringFileDescriptor, RegisterPassable
):
    """An owned file descriptor that is automatically closed/unregistered
    in its destructor.
    """

    comptime IS_REGISTERED = Self.is_registered
    comptime SETUP_FLAGS = IoUringFd[Self.is_registered].SETUP_FLAGS
    comptime REGISTER_FLAGS = IoUringFd[Self.is_registered].REGISTER_FLAGS
    comptime ENTER_FLAGS = IoUringFd[Self.is_registered].ENTER_FLAGS
    comptime SQE_FLAGS = IoUringFd[Self.is_registered].SQE_FLAGS

    var _fd: UnsafeFd
    """The underlying file descriptor."""

    # ===------------------------------------------------------------------=== #
    # Life cycle methods
    # ===------------------------------------------------------------------=== #

    @inline(.nodebug)
    def __init__(out self, *, unsafe_fd: UnsafeFd):
        """Constructs an OwnedFd from an unsafe file descriptor.

        Args:
            unsafe_fd: The unsafe file descriptor.

        Safety:
            The resource pointed to by `unsafe_fd` must be open and suitable for
            assuming ownership. The resource must not require any cleanup other
            than `close/unregister`.
        """

        debug_assert(unsafe_fd > -1, "invalid file descriptor")
        self._fd = unsafe_fd

    @inline(.nodebug)
    def __deinit__(deinit self):
        """Closes/unregisters the file descriptor."""
        comptime if Self.is_registered:
            var op = IoUringRsrcUpdate()
            op.offset = UInt32(self._fd)
            var arg = op.as_register_arg(
                unsafe_opcode=IoUringRegisterOp.UNREGISTER_RING_FDS
            )
            try:
                var res = io_uring_register(self, arg)
                debug_assert(res == 1, "failed to unregister file descriptor")
            except:
                pass
        else:
            close(unsafe_fd=self._fd)

    # ===------------------------------------------------------------------=== #
    # Trait implementations
    # ===------------------------------------------------------------------=== #

    @inline(.nodebug)
    def unsafe_fd(self) -> UnsafeFd:
        """Extracts an unsafe file descriptor.

        Returns:
            The unsafe file descriptor.
        """
        return self._fd

    @inline(.nodebug)
    def fd[o: ImmOrigin, //](ref[o] self) -> Fd[o]:
        comptime assert not Self.is_registered
        return Fd[o](unsafe_fd=self._fd)

    @inline(.nodebug)
    def io_uring_fd(self) -> IoUringFd[Self.is_registered]:
        return IoUringFd[Self.is_registered](unsafe_fd=self._fd)


@inline(.nodebug)
def unsafe_fd_as_arg(unsafe_fd: UnsafeFd) -> UnsafeFd:
    """Unsafely passes a file descriptor as an argument to the syscall.

    Args:
        unsafe_fd: The unsafe file descriptor.

    Returns:
        The unsafe file descriptor that can be passed to the syscall.

    Safety:
        The `unsafe_fd` must be a valid open file descriptor.
    """

    # TODO: Add more debug_assert's (check for IORING_REGISTER_FILES_SKIP).

    # The value of `unsafe_fd` should be in the valid range and not `-1`.
    debug_assert(unsafe_fd > -1, "invalid file descriptor")
    return unsafe_fd
