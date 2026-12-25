from io_uring.buf import BufRing


def stale(var buffers: BufRing) raises:
    var buf_guard = buffers[]
    var buf = buf_guard.unsafe_buf(index=0, len=1)
    var data = buf.data()
    buffers^.unregister()
    print(data[0])


def main():
    pass
