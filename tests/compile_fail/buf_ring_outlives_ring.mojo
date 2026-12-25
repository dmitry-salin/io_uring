from io_uring import IoUring


def consume(var ring: IoUring[]):
    pass


def stale(var ring: IoUring[]) raises:
    var buffers = ring.create_buf_ring(bgid=0, entries=8, entry_size=64)
    consume(ring^)
    buffers^.unregister()


def main():
    pass
