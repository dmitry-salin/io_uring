from .ctypes import c_uint
from .flags import BitFlags
from linux_raw.x86_64.general import *


struct ReadWriteFlags(BitFlags):
    """`RWF_*` constants for use with `preadv2` and `pwritev2`."""

    comptime dtype = DType.uint32

    comptime HIPRI = Self(bits=RWF_HIPRI)
    comptime DSYNC = Self(bits=RWF_DSYNC)
    comptime SYNC = Self(bits=RWF_SYNC)
    comptime NOWAIT = Self(bits=RWF_NOWAIT)
    comptime APPEND = Self(bits=RWF_APPEND)

    var value: c_uint

    @inline(.nodebug)
    def __init__(out self, *, bits: c_uint):
        self.value = bits

    @inline(.nodebug)
    def bits(self) -> c_uint:
        return self.value
