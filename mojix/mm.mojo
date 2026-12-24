from .ctypes import c_void, c_uint
from .fd import FileDescriptor, NoFd
from .errno import unsafe_decode_ptr, unsafe_decode_none
from linux_raw.x86_64.general import *
from linux_raw.x86_64.general import __NR_mmap, __NR_munmap, __NR_madvise
from linux_raw.x86_64.syscall import syscall
from std.sys.info import is_64bit
from std.memory import Pointer


@inline(.always)
def mmap[
    Fd: FileDescriptor
](
    *,
    unsafe_ptr: Optional[Pointer[c_void, MutUntrackedOrigin]],
    len: UInt,
    prot: ProtFlags,
    flags: MapFlags,
    fd: Fd,
    offset: UInt64,
) raises -> Pointer[c_void, MutUntrackedOrigin]:
    """Unsafely creates a file-backed memory mapping.
    [Linux]: https://man7.org/linux/man-pages/man2/mmap.2.html.

    Args:
        unsafe_ptr: The starting address hint.
        len: The length of the mapping.
        prot: The bitmask of the `ProtFlags` values.
        flags: The bitmask of the `MapFlags` values.
        fd: The file descriptor that refers to the file (or other object)
            containing the mapping.
        offset: The offset in the file (or other object) referred to by `fd`.

    Returns:
        Pointer to the mapped area.

    Raises:
        `Errno` if the syscall returned an error.

    Safety:
        Unsafe pointers and lots of special semantics.
    """
    comptime assert is_64bit()

    var address: UInt = 0
    if case .some(ptr) = unsafe_ptr:
        address = UInt(Int(ptr))
    var res = syscall[__NR_mmap, Pointer[c_void, MutUntrackedOrigin]](
        address, len, prot, flags, fd.fd(), offset
    )
    unsafe_decode_ptr(res)
    return res


@inline(.always)
def mmap_anonymous(
    *,
    unsafe_ptr: Optional[Pointer[c_void, MutUntrackedOrigin]],
    len: UInt,
    prot: ProtFlags,
    flags: MapFlags,
) raises -> Pointer[c_void, MutUntrackedOrigin]:
    """Unsafely creates an anonymous memory mapping.
    [Linux]: https://man7.org/linux/man-pages/man2/mmap.2.html.

    Args:
        unsafe_ptr: The starting address hint.
        len: The length of the mapping.
        prot: The bitmask of the `ProtFlags` values.
        flags: The bitmask of the `MapFlags` values.

    Returns:
        Pointer to the mapped area.

    Raises:
        `Errno` if the syscall returned an error.

    Safety:
        Unsafe pointers and lots of special semantics.
    """
    comptime assert is_64bit()

    var address: UInt = 0
    if case .some(ptr) = unsafe_ptr:
        address = UInt(Int(ptr))
    var res = syscall[__NR_mmap, Pointer[c_void, MutUntrackedOrigin]](
        address, len, prot, flags | MapFlags(MAP_ANONYMOUS), NoFd, 0
    )
    unsafe_decode_ptr(res)
    return res


@inline(.always)
def munmap(
    *, unsafe_ptr: Pointer[c_void, MutUntrackedOrigin], len: UInt
) raises:
    """Unsafely removes a memory mapping.
    [Linux]: https://man7.org/linux/man-pages/man2/mmap.2.html.

    Args:
        unsafe_ptr: The starting address of the range for which
                    the mapping should be removed.
        len: The length of the address range for which the mapping
             should be removed.

    Raises:
        `Errno` if the syscall returned an error.

    Safety:
        Unsafe pointers and lots of special semantics.
    """
    var res = syscall[__NR_munmap, Scalar[DType.int64]](unsafe_ptr, len)
    unsafe_decode_none(res)


@inline(.always)
def madvise(
    *,
    unsafe_ptr: Pointer[c_void, MutUntrackedOrigin],
    len: UInt,
    advice: Advice,
) raises:
    """Unsafely declares the expected access pattern for the memory mapping.
    [Linux]: https://man7.org/linux/man-pages/man2/madvise.2.html.

    Args:
        unsafe_ptr: Starting address of the mapping range.
        len: The length of the mapping address range.
        advice: One of the `Advice` values.

    Raises:
        `Errno` if the syscall returned an error.

    Safety:
        `unsafe_ptr` must be a valid pointer to memory that is appropriate
         to call `madvise` on. Some forms of `advice` may mutate the memory
         or evoke a variety of side-effects on the mapping and/or the file.
    """
    var res = syscall[__NR_madvise, Scalar[DType.int64]](
        unsafe_ptr, len, advice
    )
    unsafe_decode_none(res)


struct MapFlags(Defaultable, TrivialRegisterPassable):
    """`MAP_*` flags for use with `mmap` and `mmap_anonymous`."""

    comptime SHARED = Self(MAP_SHARED)
    comptime SHARED_VALIDATE = Self(MAP_SHARED_VALIDATE)
    comptime PRIVATE = Self(MAP_PRIVATE)
    comptime DENYWRITE = Self(MAP_DENYWRITE)
    comptime FIXED = Self(MAP_FIXED)
    comptime FIXED_NOREPLACE = Self(MAP_FIXED_NOREPLACE)
    comptime GROWSDOWN = Self(MAP_GROWSDOWN)
    comptime HUGETLB = Self(MAP_HUGETLB)
    comptime HUGE_2MB = Self(MAP_HUGE_2MB)
    comptime HUGE_1GB = Self(MAP_HUGE_1GB)
    comptime LOCKED = Self(MAP_LOCKED)
    comptime NORESERVE = Self(MAP_NORESERVE)
    comptime POPULATE = Self(MAP_POPULATE)
    comptime STACK = Self(MAP_STACK)
    comptime SYNC = Self(MAP_SYNC)
    comptime UNINITIALIZED = Self(MAP_UNINITIALIZED)

    var value: c_uint

    @inline(.nodebug)
    def __init__(out self):
        self.value = 0

    @inline(.nodebug)
    @implicit
    def __init__(out self, value: c_uint):
        self.value = value

    @inline(.nodebug)
    def __or__(self, rhs: Self) -> Self:
        """Returns `self | rhs`.

        Args:
            rhs: The RHS value.

        Returns:
            `self | rhs`.
        """
        return self.value | rhs.value

    @inline(.nodebug)
    def __ior__(mut self, rhs: Self):
        """Computes `self | rhs` and saves the result in self.

        Args:
            rhs: The RHS value.
        """
        self = self | rhs


struct ProtFlags(Defaultable, TrivialRegisterPassable):
    """`PROT_*` flags for use with `mmap`."""

    comptime NONE = Self(PROT_NONE)
    comptime READ = Self(PROT_READ)
    comptime WRITE = Self(PROT_WRITE)
    comptime EXEC = Self(PROT_EXEC)

    var value: c_uint

    @inline(.nodebug)
    def __init__(out self):
        self.value = 0

    @inline(.nodebug)
    @implicit
    def __init__(out self, value: c_uint):
        self.value = value

    @inline(.nodebug)
    def __or__(self, rhs: Self) -> Self:
        """Returns `self | rhs`.

        Args:
            rhs: The RHS value.

        Returns:
            `self | rhs`.
        """
        return self.value | rhs.value


struct Advice(TrivialRegisterPassable):
    """`POSIX_MADV_*` constants for use with `madvise`."""

    comptime NORMAL = Self(unsafe_id=MADV_NORMAL)
    comptime RANDOM = Self(unsafe_id=MADV_RANDOM)
    comptime SEQUENTIAL = Self(unsafe_id=MADV_SEQUENTIAL)
    comptime WILLNEED = Self(unsafe_id=MADV_WILLNEED)
    comptime DONTNEED = Self(unsafe_id=MADV_DONTNEED)
    comptime FREE = Self(unsafe_id=MADV_FREE)
    comptime REMOVE = Self(unsafe_id=MADV_REMOVE)
    comptime DONTFORK = Self(unsafe_id=MADV_DONTFORK)
    comptime DOFORK = Self(unsafe_id=MADV_DOFORK)
    comptime HWPOISON = Self(unsafe_id=MADV_HWPOISON)
    comptime SOFT_OFFLINE = Self(unsafe_id=MADV_SOFT_OFFLINE)
    comptime MERGEABLE = Self(unsafe_id=MADV_MERGEABLE)
    comptime UNMERGEABLE = Self(unsafe_id=MADV_UNMERGEABLE)
    comptime HUGEPAGE = Self(unsafe_id=MADV_HUGEPAGE)
    comptime NOHUGEPAGE = Self(unsafe_id=MADV_NOHUGEPAGE)
    comptime DONTDUMP = Self(unsafe_id=MADV_DONTDUMP)
    comptime DODUMP = Self(unsafe_id=MADV_DODUMP)
    comptime WIPEONFORK = Self(unsafe_id=MADV_WIPEONFORK)
    comptime KEEPONFORK = Self(unsafe_id=MADV_KEEPONFORK)
    comptime COLD = Self(unsafe_id=MADV_COLD)
    comptime PAGEOUT = Self(unsafe_id=MADV_PAGEOUT)
    comptime POPULATE_READ = Self(unsafe_id=MADV_POPULATE_READ)
    comptime POPULATE_WRITE = Self(unsafe_id=MADV_POPULATE_WRITE)
    comptime DONTNEED_LOCKED = Self(unsafe_id=MADV_DONTNEED_LOCKED)
    comptime COLLAPSE = Self(unsafe_id=MADV_COLLAPSE)

    var id: c_uint

    @inline(.nodebug)
    def __init__(out self, *, unsafe_id: c_uint):
        self.id = unsafe_id
