from std.sys._assembly import inlined_assembly


# ===----------------------------------------------------------------------===#
# 0-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    nr: IntLiteral,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
]() -> result_type:
    """Generates assembly via inline for syscall with 0 args."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + mem,
        has_side_effect=has_side_effect,
    ](nr)


# ===----------------------------------------------------------------------===#
# 1-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    //,
    nr: IntLiteral,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](arg0: arg0_type) -> result_type:
    """Generates assembly via inline for syscall with 1 arg."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + ",{rdi}" + mem,
        has_side_effect=has_side_effect,
    ](nr, arg0)


# ===----------------------------------------------------------------------===#
# 2-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    //,
    nr: IntLiteral,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](arg0: arg0_type, arg1: arg1_type) -> result_type:
    """Generates assembly via inline for syscall with 2 args."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + ",{rdi},{rsi}" + mem,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1)


# ===----------------------------------------------------------------------===#
# 3-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    //,
    nr: IntLiteral,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](arg0: arg0_type, arg1: arg1_type, arg2: arg2_type) -> result_type:
    """Generates assembly via inline for syscall with 3 args."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + ",{rdi},{rsi},{rdx}" + mem,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2)


# ===----------------------------------------------------------------------===#
# 4-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    arg3_type: TrivialRegisterPassable,
    //,
    nr: IntLiteral,
    result_type: TrivialRegisterPassable,
    /,
    *,
    has_side_effect: Bool = True,
    uses_memory: Bool = True,
](
    arg0: arg0_type, arg1: arg1_type, arg2: arg2_type, arg3: arg3_type
) -> result_type:
    """Generates assembly via inline for syscall with 4 args."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + ",{rdi},{rsi},{rdx},{r10}" + mem,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2, arg3)


# ===----------------------------------------------------------------------===#
# 5-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    arg3_type: TrivialRegisterPassable,
    arg4_type: TrivialRegisterPassable,
    //,
    nr: IntLiteral,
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
    """Generates assembly via inline for syscall with 5 args."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + ",{rdi},{rsi},{rdx},{r10},{r8}" + mem,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2, arg3, arg4)


# ===----------------------------------------------------------------------===#
# 6-arg
# ===----------------------------------------------------------------------===#


@inline(.nodebug)
def syscall[
    arg0_type: TrivialRegisterPassable,
    arg1_type: TrivialRegisterPassable,
    arg2_type: TrivialRegisterPassable,
    arg3_type: TrivialRegisterPassable,
    arg4_type: TrivialRegisterPassable,
    arg5_type: TrivialRegisterPassable,
    //,
    nr: IntLiteral,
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
    """Generates assembly via inline for syscall with 6 args."""
    comptime has_out = result_type != NoneType
    comptime out = "={rax},0" if has_out else "{rax}"
    comptime mem = ",~{rcx},~{r11},~{memory}" if uses_memory else ",~{rcx},~{r11}"
    return inlined_assembly[
        "syscall",
        result_type,
        constraints=out + ",{rdi},{rsi},{rdx},{r10},{r8},{r9}" + mem,
        has_side_effect=has_side_effect,
    ](nr, arg0, arg1, arg2, arg3, arg4, arg5)
