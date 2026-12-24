from io_uring import IoUring
from io_uring.buf import BufRing


def stale(ring: IoUring[], var buffers: BufRing) raises:
    var buf_guard = buffers[]
    var buf = buf_guard.unsafe_buf(index=0, len=1)
    var data = buf.data()
    ring.unsafe_delete_buf_ring(buffers^)
    print(data[0])


def main():
    pass
