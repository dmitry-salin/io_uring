from .ctypes import c_uint
from linux_raw.x86_64.general import *


struct ReadWriteFlags(TrivialRegisterPassable):
    """`RWF_*` constants for use with `preadv2` and `pwritev2`."""

    comptime HIPRI = Self(RWF_HIPRI)
    comptime DSYNC = Self(RWF_DSYNC)
    comptime SYNC = Self(RWF_SYNC)
    comptime NOWAIT = Self(RWF_NOWAIT)
    comptime APPEND = Self(RWF_APPEND)

    var value: c_uint

    @inline(.nodebug)
    @implicit
    def __init__(out self, value: c_uint):
        self.value = value
