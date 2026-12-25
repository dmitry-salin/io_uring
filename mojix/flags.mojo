"""Shared operators for the kernel's bit flags."""


trait BitFlags(Boolable, Defaultable, Equatable, TrivialRegisterPassable):
    """A set of flags stored as one unsigned integer.

    A type supplies its storage and the two conversions. A default-constructed
    value has no flags set.
    """

    comptime dtype: DType
    """The type of the integer."""

    def __init__(out self, *, bits: Scalar[Self.dtype]):
        """Construct flags from their raw integer."""
        ...

    def bits(self) -> Scalar[Self.dtype]:
        """Return the raw integer."""
        ...

    @inline(.nodebug)
    def __or__(self, rhs: Self) -> Self:
        """Return the flags set in either operand."""
        return Self(bits=self.bits() | rhs.bits())

    @inline(.nodebug)
    def __ior__(mut self, rhs: Self):
        """Add the flags set in `rhs`."""
        self = self | rhs

    @inline(.nodebug)
    def __and__(self, rhs: Self) -> Self:
        """Return the flags set in both operands."""
        return Self(bits=self.bits() & rhs.bits())

    @inline(.nodebug)
    def __bool__(self) -> Bool:
        """Return whether any flag is set."""
        return self.bits() != 0

    @inline(.nodebug)
    def contains(self, flags: Self) -> Bool:
        """Return whether every flag in `flags` is set."""
        return self & flags == flags
