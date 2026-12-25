"""Raw system calls, one overload for each number of arguments."""

from std.sys._assembly import inlined_assembly
from .utils import is_aarch64, is_x86_64

# The number goes in rax on x86-64, where it shares the register with the
# result, and in x8 on aarch64.
comptime _INSTRUCTION = "syscall" if is_x86_64() else "svc #0"
comptime _RESULT = "={rax},0" if is_x86_64() else "={x0},{x8}"
comptime _CLOBBERS = ",~{rcx},~{r11}" if is_x86_64() else ""


@inline(.nodebug)
def syscall[
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
]() -> result_type:
    """Make a system call with 0 arguments.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr)


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    //,
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](arg0: arg0_type) -> result_type:
    """Make a system call with 1 argument.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime arguments = ",{rdi}" if is_x86_64() else ",{x0}"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + arguments + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr, arg0)


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    //,
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](arg0: arg0_type, arg1: arg1_type) -> result_type:
    """Make a system call with 2 arguments.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime arguments = ",{rdi},{rsi}" if is_x86_64() else ",{x0},{x1}"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + arguments + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1)


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    //,
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](arg0: arg0_type, arg1: arg1_type, arg2: arg2_type) -> result_type:
    """Make a system call with 3 arguments.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime arguments = ",{rdi},{rsi},{rdx}" if is_x86_64() else ",{x0},{x1},{x2}"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + arguments + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2)


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    arg3_type: TrivialRegisterPassable,
    //,
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](
    arg0: arg0_type, arg1: arg1_type, arg2: arg2_type, arg3: arg3_type
) -> result_type:
    """Make a system call with 4 arguments.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime arguments = ",{rdi},{rsi},{rdx},{r10}" if is_x86_64() else ",{x0},{x1},{x2},{x3}"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + arguments + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2, arg3)


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    arg3_type: TrivialRegisterPassable,
    arg4_type: TrivialRegisterPassable,
    //,
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](
    arg0: arg0_type,
    arg1: arg1_type,
    arg2: arg2_type,
    arg3: arg3_type,
    arg4: arg4_type,
) -> result_type:
    """Make a system call with 5 arguments.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime arguments = ",{rdi},{rsi},{rdx},{r10},{r8}" if is_x86_64() else ",{x0},{x1},{x2},{x3},{x4}"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + arguments + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2, arg3, arg4)


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    arg3_type: TrivialRegisterPassable,
    arg4_type: TrivialRegisterPassable,
    arg5_type: TrivialRegisterPassable,
    //,
    nr: Int,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](
    arg0: arg0_type,
    arg1: arg1_type,
    arg2: arg2_type,
    arg3: arg3_type,
    arg4: arg4_type,
    arg5: arg5_type,
) -> result_type:
    """Make a system call with 6 arguments.

    Set `uses_memory` to False only if no argument points to memory.
    """
    comptime assert (
        is_x86_64() or is_aarch64()
    ), "io_uring supports x86-64 and aarch64"
    comptime arguments = ",{rdi},{rsi},{rdx},{r10},{r8},{r9}" if is_x86_64() else ",{x0},{x1},{x2},{x3},{x4},{x5}"
    comptime memory = ",~{memory}" if uses_memory else ""
    return inlined_assembly[
        _INSTRUCTION,
        result_type,
        constraints=_RESULT + arguments + _CLOBBERS + memory,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2, arg3, arg4, arg5)
